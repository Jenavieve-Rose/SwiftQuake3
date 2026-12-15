// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// The port's world of entities, run by the steps of a trace and written as the rows id's code gives.
///
/// `Reference/id/world.c` draws the same entities and questions from the same seeds. The order of the draws is part of
/// the format: change both files or neither.
///
/// ```swift
/// var replay = WorldReplay(map: map, machine: machine)
/// for step in trace.steps { #expect(try replay.run(step) == step.rows) }
/// ```
struct WorldReplay: ~Copyable {
    /// The entities that the steps use are numbered from 1 to this.
    private static let entityLimit = 48

    /// The number of sectors that id prints.
    ///
    /// It has room for more than it uses.
    private static let printedSectorCount = 64

    /// What an entity can be made of.
    private static let contents: [ContentFlags] = [.body, .solid, .corpse, .trigger]

    /// The machine whose memory has the entities.
    private var machine: VirtualMachine

    /// The world.
    private var world: ServerWorld

    /// Where the entities are in the memory.
    private let entities = GameStateLayout(entityStart: 0x1000, entityStride: 520, entityCount: 1024)

    /// Creates a replay without entities.
    ///
    /// - Parameters:
    ///   - map: The map.
    ///   - machine: A machine whose memory is empty.
    init(map: CollisionMap, machine: consuming VirtualMachine) {
        self.machine = machine
        world = ServerWorld(map: map)
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a trace.
    /// - Returns: The rows id's code gives when the port agrees with it.
    /// - Throws: The world's error.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        if step.verb == "sectors" { return sectorRows() }
        var queries = CollisionQueries(map: world.map, seed: step.number(0))
        var rows: [[String]] = []
        for _ in 0..<step.number(1) {
            switch step.verb {
            case "place": rows.append(try place(&queries))
            case "nearby": rows += try nearby(&queries, limit: step.number(2))
            case "hits": rows += try hits(&queries, shape: step.field(2) == "capsule" ? .capsule : .box)
            case "contents": rows.append(try contents(&queries))
            default: Issue.record("unknown step \(step)")
            }
        }
        return rows
    }

    /// Returns the number of entities in each sector (`SV_SectorList_f`).
    ///
    /// - Returns: The row that id prints.
    private func sectorRows() -> [[String]] {
        let counts = world.sectorCounts
        let lines = (0..<Self.printedSectorCount).map { index in
            "sector \(index): \(index < counts.count ? counts[index] : 0) entities\n"
        }
        return [["print", lines.joined()]]
    }

    /// Moves an entity somewhere else, or takes it out of the world (`PlaceEntity`).
    ///
    /// - Parameter queries: The source of every draw.
    /// - Returns: The entity's row.
    /// - Throws: The world's error.
    private mutating func place(_ queries: inout CollisionQueries) throws -> [String] {
        let number = 1 + queries.choice(of: Self.entityLimit)
        let kind = queries.choice(of: 8)
        let entity = try machine.memory.entity(number, in: entities)
        machine.memory.setNumber(.number, at: entity, to: Int32(number))
        guard kind != 0 else {
            try world.unlink(entity, in: &machine.memory)
            return row(of: entity)
        }
        machine.memory.setNumber(.isMapModel, at: entity, to: 0)
        machine.memory.setNumber(.flags, at: entity, to: kind < 3 ? ServerEntityFlags.capsule.rawValue : 0)
        if kind > 5, world.map.modelCount > 1 {
            let name = "*\(1 + queries.choice(of: world.map.modelCount - 1))"
            try world.setMapModel(name, of: entity, in: &machine.memory)
        } else {
            let box = queries.box()
            machine.memory.setVector(.minimums, at: entity, to: box.minimum)
            machine.memory.setVector(.maximums, at: entity, to: box.maximum)
            let contents = Self.contents[queries.choice(of: 4)]
            machine.memory.setNumber(.contents, at: entity, to: Int32(bitPattern: contents.rawValue))
        }
        let origin = queries.point(in: world.map.bounds(of: .world), margin: 64)
        var angles = Vector3()
        if queries.choice(of: 2) != 0 { for axis in 0..<3 { angles[axis] = queries.signed(upTo: 360) } }
        machine.memory.setVector(.origin, at: entity, to: origin)
        machine.memory.setVector(.angles, at: entity, to: angles)
        // Clients are told another place, so that a mix-up shows. 92 and 116 are `s.origin` and `s.angles`.
        try machine.memory.writeVector(
            Vector3(origin.x, origin.y, origin.z + 8), at: VMAddress(rawValue: entity.rawValue + 92))
        try machine.memory.writeVector(
            Vector3(angles.x, angles.y + 45, angles.z), at: VMAddress(rawValue: entity.rawValue + 116))
        let hasOwner = queries.choice(of: 3) == 0
        let owner = hasOwner ? Int32(1 + queries.choice(of: Self.entityLimit)) : ServerWorld.noEntity
        machine.memory.setNumber(.owner, at: entity, to: owner)
        try world.link(entity, in: &machine.memory)
        return row(of: entity)
    }

    /// Returns what linking wrote (`WriteEntity`).
    ///
    /// - Parameter entity: The entity's address.
    /// - Returns: The row.
    private func row(of entity: GameEntityHandle) -> [String] {
        let numbers = [SharedEntityNumber.number, .isLinked, .linkCount].map { machine.memory.number($0, at: entity) }
        let solid = String(UInt32(bitPattern: machine.memory.number(.solid, at: entity)), radix: 16)
        let low = machine.memory.vector(.worldMinimums, at: entity)
        let high = machine.memory.vector(.worldMaximums, at: entity)
        let place = world.places[Int(numbers[0])]
        return ["entity"] + numbers.map(String.init) + [solid, low.bits + high.bits]
            + ([place.area, place.secondArea, place.lastCluster] + place.clusters).map(String.init)
    }

    /// Lists the entities in a random box (`ListEntities`).
    ///
    /// - Parameters:
    ///   - queries: The source of every draw.
    ///   - limit: The most entities to list.
    /// - Returns: What id prints when there are more, and the list.
    /// - Throws: The world's error.
    private func nearby(_ queries: inout CollisionQueries, limit: Int) throws -> [[String]] {
        let point = queries.point(in: world.map.bounds(of: .world))
        let size = queries.box()
        let box = Bounds(minimum: point + size.minimum * 4, maximum: point + size.maximum * 4)
        let found = try world.entities(in: box, limit: limit, among: entities, in: machine.memory)
        let warning = String(repeating: "SV_AreaEntities: MAXCOUNT\n", count: found.overflowCount)
        return (warning.isEmpty ? [] : [["print", warning]]) + [["nearby"] + found.numbers.map(String.init)]
    }

    /// Draws the entity that a question passes over, or none (`RandomPassed`).
    ///
    /// - Parameter queries: The source of every draw.
    /// - Returns: The entity's number.
    private func passed(_ queries: inout CollisionQueries) -> Int32 {
        queries.choice(of: 3) != 0 ? Int32(1 + queries.choice(of: Self.entityLimit)) : ServerWorld.noEntity
    }

    /// Runs a random trace against everything, and then against one entity (`TraceEntities`).
    ///
    /// - Parameters:
    ///   - queries: The source of every draw.
    ///   - shape: What moves.
    /// - Returns: The entity that was hit and both results.
    /// - Throws: The world's error.
    private mutating func hits(
        _ queries: inout CollisionQueries, shape: TraceQuery.Shape
    ) throws -> [[String]] {
        let start = queries.openPoint()
        var end = queries.end(from: start)
        let target = queries.choice(of: 2 * Self.entityLimit)
        let entity = try machine.memory.entity(1 + target % Self.entityLimit, in: entities)
        if target < Self.entityLimit { end = machine.memory.vector(.origin, at: entity) }
        let box = queries.box()
        let query = TraceQuery(start: start, end: end, box: box, shape: shape, mask: queries.mask())
        let hit = try world.trace(query, passing: passed(&queries), among: entities, in: machine.memory)
        let rows = [["hit", String(hit.entity)], hit.result.captureRow]
        guard !machine.memory.contents(of: entity).isDisjoint(with: query.mask) else { return rows + [["passes"]] }
        return rows + [try world.clip(query, to: entity, in: machine.memory).captureRow]
    }

    /// Returns what is at a random point in or near an entity (`WriteContents`).
    ///
    /// A point in a capsule is only marked: id's 1.32b stops the game there, and the capture's copy of id's code tests
    /// the planes of whatever box was made last.
    ///
    /// - Parameter queries: The source of every draw.
    /// - Returns: The row.
    /// - Throws: The world's error.
    private func contents(_ queries: inout CollisionQueries) throws -> [String] {
        let entity = try machine.memory.entity(1 + queries.choice(of: Self.entityLimit), in: entities)
        let box = Bounds(
            minimum: machine.memory.vector(.worldMinimums, at: entity),
            maximum: machine.memory.vector(.worldMaximums, at: entity))
        let point = queries.point(in: box, margin: 4)
        let passed = passed(&queries)
        let here = Bounds(minimum: point, maximum: point)
        for number in try world.entities(in: here, among: entities, in: machine.memory).numbers where number != passed {
            let other = try machine.memory.entity(number, in: entities)
            if case .capsule = try world.model(of: other, in: machine.memory) { return ["capsule"] }
        }
        let contents = try world.contents(at: point, passing: passed, among: entities, in: machine.memory)
        return ["contents", contents.digits]
    }
}
