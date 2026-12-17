// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests of entities in a made-up room, with answers worked out by hand (T7.1).
///
/// The room goes from −512 to 512 in x and y and from 0 to 256 in z. `Reference/collision.py` describes the rest.
@Suite("Server world")
struct ServerWorldTests {
    /// The room.
    private let map: CollisionMap

    /// Where the tests keep their entities.
    private let entities = GameStateLayout(entityStart: 0x1000, entityStride: 600, entityCount: 64)

    /// Loads the room, which the collision trace carries.
    ///
    /// - Throws: The decoder's error, or an expectation's when the trace has no room.
    init() throws {
        let neighbour = #filePath.replacingOccurrences(of: "Quake3ServerTests", with: "Quake3CollisionTests")
        let trace = try ReferenceTrace(named: "collision.txt", besideTestFile: neighbour)
        map = try CollisionMap(TestMaps.file("maps/room.bsp", in: trace))
    }

    /// Returns a machine with empty memory.
    ///
    /// - Returns: The machine.
    /// - Throws: The decoder's error.
    private func machine() throws -> VirtualMachine {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(4, 8)
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        return VirtualMachine(program: program, name: "test", handler: SilentHost())
    }

    /// Makes an entity with a box of 16 units to every side, and links it.
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - origin: Where it is.
    ///   - world: The world.
    ///   - memory: The memory.
    /// - Returns: The entity's address.
    /// - Throws: The world's error.
    @discardableResult
    private func add(
        _ number: Int, at origin: Vector3, to world: inout ServerWorld, in memory: inout VMMemory
    ) throws -> GameEntityHandle {
        let entity = try memory.entity(number, in: entities)
        memory.setNumber(.number, at: entity, to: Int32(number))
        memory.setNumber(.contents, at: entity, to: Int32(bitPattern: ContentFlags.body.rawValue))
        memory.setNumber(.owner, at: entity, to: ServerWorld.noEntity)
        memory.setVector(.minimums, at: entity, to: Vector3(repeating: -16))
        memory.setVector(.maximums, at: entity, to: Vector3(repeating: 16))
        memory.setVector(.origin, at: entity, to: origin)
        try world.link(entity, in: &memory)
        return entity
    }

    @Test("The room has 31 parts, and an entity is in the smallest that holds it")
    func sectors() throws {
        var sectors = WorldSectors(world: map.bounds(of: .world))
        #expect(sectors.entityCounts.count == 31)
        let middle = sectors.insert(1, in: Bounds(minimum: Vector3(repeating: -1), maximum: Vector3(repeating: 1)))
        let corner = sectors.insert(2, in: Bounds(minimum: Vector3(500, 500, 0), maximum: Vector3(510, 510, 9)))
        #expect(middle == 0)
        // The half above a line always comes first, so the corner with the highest numbers is four steps down.
        #expect(corner == 4)
        sectors.remove(2, from: corner)
        #expect(sectors.entityCounts.reduce(0, +) == 1)
    }

    @Test("Linking gives an entity its box, its size and a count, and unlinking takes it out")
    func linking() throws {
        var machine = try machine()
        var world = ServerWorld(map: map)
        let entity = try add(5, at: Vector3(100, -100, 64), to: &world, in: &machine.memory)
        let low = machine.memory.vector(.worldMinimums, at: entity)
        let high = machine.memory.vector(.worldMaximums, at: entity)
        #expect(low == Vector3(83, -117, 47))
        #expect(high == Vector3(117, -83, 81))
        let numbers = [SharedEntityNumber.isLinked, .linkCount, .solid].map { machine.memory.number($0, at: entity) }
        #expect(numbers == [1, 1, 48 << 16 | 16 << 8 | 16])
        try world.link(entity, in: &machine.memory)
        let again = machine.memory.number(.linkCount, at: entity)
        let linkedCount = world.sectorCounts.reduce(0, +)
        #expect(again == 2)
        #expect(linkedCount == 1)
        try world.unlink(entity, in: &machine.memory)
        let isLinked = machine.memory.number(.isLinked, at: entity)
        let remaining = world.sectorCounts.reduce(0, +)
        #expect(isLinked == 0)
        #expect(remaining == 0)
    }

    @Test("A box lists the newest first, with those that only touch it, up to the limit")
    func boxes() throws {
        var machine = try machine()
        var world = ServerWorld(map: map)
        for number in 1...4 { try add(number, at: Vector3(0, -100, 64), to: &world, in: &machine.memory) }
        try add(5, at: Vector3(300, -100, 64), to: &world, in: &machine.memory)
        let box = Bounds(minimum: Vector3(17, -100, 64), maximum: Vector3(20, -90, 70))
        let all = try world.entities(in: box, among: entities, in: machine.memory)
        #expect(all.numbers == [4, 3, 2, 1])
        #expect(all.overflowCount == 0)
        let some = try world.entities(in: box, limit: 3, among: entities, in: machine.memory)
        #expect(some.numbers == [4, 3, 2])
        #expect(some.overflowCount == 1)
        let beside = Bounds(minimum: Vector3(17.5, -100, 64), maximum: Vector3(20, -90, 70))
        let none = try world.entities(in: beside, among: entities, in: machine.memory)
        #expect(none.numbers.isEmpty)
    }

    @Test("A trace stops at the nearest entity, but not at itself, its owner's things or its own")
    func traces() throws {
        var machine = try machine()
        var world = ServerWorld(map: map)
        let near = try add(1, at: Vector3(0, -100, 64), to: &world, in: &machine.memory)
        try add(2, at: Vector3(100, -100, 64), to: &world, in: &machine.memory)
        try add(3, at: Vector3(-200, -100, 64), to: &world, in: &machine.memory)
        let query = TraceQuery(start: Vector3(-200, -100, 64), end: Vector3(200, -100, 64), mask: [.solid, .body])
        let first = try world.trace(query, passing: 3, among: entities, in: machine.memory)
        #expect(first.entity == 1)
        #expect(first.result.endPosition == Vector3(-16.125, -100, 64))
        machine.memory.setNumber(.owner, at: near, to: 3)
        let second = try world.trace(query, passing: 3, among: entities, in: machine.memory)
        #expect(second.entity == 2)
        let inside = try world.trace(query, passing: ServerWorld.noEntity, among: entities, in: machine.memory)
        #expect(inside.entity == 1)
        #expect(inside.result.startsInSolid && !inside.result.isAllSolid)
        var blind = query
        blind.mask = .solid
        let free = try world.trace(blind, passing: 3, among: entities, in: machine.memory)
        #expect(free.entity == ServerWorld.noEntity)
        #expect(free.result.fraction == 1)
    }

    @Test("A trace passing -1 takes the owner from the word before entity 0, as id's server reads it")
    func passingNoEntity() throws {
        var machine = try machine()
        var world = ServerWorld(map: map)
        let owned = try add(1, at: Vector3(0, -100, 64), to: &world, in: &machine.memory)
        machine.memory.setNumber(.owner, at: owned, to: 5)
        let query = TraceQuery(start: Vector3(-200, -100, 64), end: Vector3(200, -100, 64), mask: [.solid, .body])
        let ownerBefore = GameEntityHandle(rawValue: entities.entityStart - entities.entityStride)
        machine.memory.setNumber(.owner, at: ownerBefore, to: 0)
        #expect(try world.trace(query, passing: -1, among: entities, in: machine.memory).entity == 1)
        machine.memory.setNumber(.owner, at: ownerBefore, to: 5)
        #expect(try world.trace(query, passing: -1, among: entities, in: machine.memory).entity == ServerWorld.noEntity)
        let native = GameStateLayout(entityCount: 64)
        #expect(try ServerWorld.owner(ofPassed: -1, among: native, in: machine.memory) == ServerWorld.noEntity)
    }

    @Test("An impossible number and a model the map lacks end the game")
    func faults() throws {
        var machine = try machine()
        var world = ServerWorld(map: map)
        let entity = try machine.memory.entity(1, in: entities)
        machine.memory.setNumber(.number, at: entity, to: 1024)
        var failure: EngineError?
        do { try world.link(entity, in: &machine.memory) } catch { failure = error }
        #expect(failure == .drop("SV_SvEntityForGentity: bad gEnt"))
        machine.memory.setNumber(.number, at: entity, to: 1)
        machine.memory.setNumber(.isMapModel, at: entity, to: 1)
        machine.memory.setNumber(.modelIndex, at: entity, to: 999)
        var reason: VMError.Reason?
        do { _ = try world.model(of: entity, in: machine.memory) } catch { reason = error }
        #expect(reason == .host(.drop("CM_InlineModel: bad number")))
    }

    @Test(
        "Sizes fit a byte each",
        arguments: [
            (15, -24, 32, 0x40180F), (0, 5, -90, 0x010101), (9999, -9999, 9999, 0xFFFFFF),
            (.nan, .nan, .nan, 0x010101),
        ] as [(Float, Float, Float, Int32)])
    func packedSize(width: Float, low: Float, high: Float, expected: Int32) {
        let box = Bounds(minimum: Vector3(-width, -width, low), maximum: Vector3(width, width, high))
        #expect(box.packedSize == expected)
    }
}
