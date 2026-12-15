// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The calls for the world: where the entities are, linking them, and the questions about them
/// (`SV_GameSystemCalls`, `sv_world.c`).
extension GameBridge {
    /// The size of a trace's result in the module's memory (`trace_t`, `q_shared.h`).
    static let traceSize = 56

    /// Carries out a call for the world.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` without a map or for
    ///   an error id's engine reports.
    func performWorldCall(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        if call == .locateGameData {
            layout = GameStateLayout(
                entityStart: arguments.integer(0, in: memory), entityStride: arguments.integer(2, in: memory),
                entityCount: arguments.count(1, in: memory), playerStart: arguments.integer(3, in: memory),
                playerStride: arguments.integer(4, in: memory))
            return 0
        }
        // The world is taken out while the call runs, so that changing it doesn't copy it.
        guard var world = world.take() else { throw EngineError.drop("The server has no map") }
        let answer: Int32
        do {
            answer = try perform(call, arguments, in: &memory, world: &world)
        } catch {
            self.world = consume world
            throw error
        }
        self.world = consume world
        return answer
    }

    /// Carries out a call that needs the map.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    ///   - world: The map and its entities.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` for an error id's
    ///   engine reports.
    private func perform(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory, world: inout ServerWorld
    ) throws -> Int32 {
        switch call {
        case .trace, .traceCapsule:
            try trace(arguments, shape: call == .trace ? .box : .capsule, in: &memory, world: &world)
        case .pointContents:
            let point = try memory.vector(at: try arguments.address(0, in: memory))
            let contents = try world.contents(
                at: point, passing: arguments.integer(1, in: memory), among: layout, in: memory)
            return Int32(bitPattern: contents.rawValue)
        case .entitiesInBox: return try listEntities(arguments, in: &memory, world: world)
        case .entityContact, .entityContactCapsule:
            let box = Bounds(
                minimum: try memory.vector(at: try arguments.address(0, in: memory)),
                maximum: try memory.vector(at: try arguments.address(1, in: memory)))
            let entity = try entity(arguments.address(2, in: memory), in: memory)
            return try world.touches(box, entity: entity, shape: call == .entityContact ? .box : .capsule, in: memory)
                ? 1 : 0
        case .isInPotentiallyVisibleSet, .isInPotentiallyVisibleSetIgnoringPortals:
            let viewer = try memory.vector(at: try arguments.address(0, in: memory))
            let target = try memory.vector(at: try arguments.address(1, in: memory))
            return world.canSee(target, from: viewer, ignoringPortals: call != .isInPotentiallyVisibleSet) ? 1 : 0
        case .areasConnected:
            return world.areas.areConnected(
                Int(arguments.integer(0, in: memory)), Int(arguments.integer(1, in: memory))) ? 1 : 0
        default: try change(call, arguments, in: &memory, world: &world)
        }
        return 0
    }

    /// Runs one of the world calls that change the world: linking and unlinking entities, giving one a map
    /// model, and opening or closing an area portal.
    ///
    /// - Parameters:
    ///   - call: The call; any other does nothing.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    ///   - world: The map and its entities.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` for an error id's
    ///   engine reports.
    private func change(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory, world: inout ServerWorld
    ) throws {
        switch call {
        case .linkEntity:
            let entity = try entity(arguments.address(0, in: memory), in: memory)
            if try world.link(entity, in: &memory), state == .loading {
                let low = memory.vector(.worldMinimums, at: entity)
                printDeveloper(
                    "Object \(memory.number(.number, at: entity)) touching 3 areas at "
                        + "\(low.x.sixDecimals) \(low.y.sixDecimals) \(low.z.sixDecimals)\n")
            }
        case .unlinkEntity: try world.unlink(try entity(arguments.address(0, in: memory), in: memory), in: &memory)
        case .setMapModel:
            let entity = try entity(arguments.address(0, in: memory), in: memory)
            try world.setMapModel(try arguments.string(1, in: memory), of: entity, in: &memory)
        case .adjustAreaPortal:
            let entity = try entity(arguments.address(0, in: memory), in: memory)
            try world.adjustPortal(
                of: try ServerWorld.index(of: entity, in: memory), isOpen: arguments.integer(1, in: memory) != 0)
        default: break
        }
    }

    /// Checks that an entity's shared part is in the memory.
    ///
    /// - Parameters:
    ///   - address: The entity's address, as the module gave it.
    ///   - memory: The module's memory.
    /// - Returns: The entity's handle.
    /// - Throws: `VMError.Reason.invalidAddress` when the shared part isn't all inside.
    private func entity(_ address: VMAddress, in memory: borrowing VMMemory) throws(VMError.Reason) -> GameEntityHandle
    {
        try memory.withSpan(at: address, count: VMMemory.sharedEntitySize) { _ in }
        return GameEntityHandle(rawValue: address.rawValue)
    }

    /// Traces a box or capsule through the world and the entities, and writes the result (`SV_Trace`).
    ///
    /// - Parameters:
    ///   - arguments: The result, the start, the box's corners (either may be missing for a point), the end, the
    ///     entity to pass over and what stops the trace.
    ///   - shape: What moves.
    ///   - memory: The module's memory.
    ///   - world: The map and its entities.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func trace(
        _ arguments: SystemCallArguments, shape: TraceQuery.Shape, in memory: inout VMMemory,
        world: inout ServerWorld
    ) throws(VMError.Reason) {
        let query = TraceQuery(
            start: try memory.vector(at: try arguments.address(1, in: memory)),
            end: try memory.vector(at: try arguments.address(4, in: memory)),
            box: Bounds(
                minimum: try arguments.optionalAddress(2, in: memory).map { a throws(VMError.Reason) in
                    try memory.vector(at: a)
                } ?? Vector3(),
                maximum: try arguments.optionalAddress(3, in: memory).map { a throws(VMError.Reason) in
                    try memory.vector(at: a)
                } ?? Vector3()),
            shape: shape,
            mask: ContentFlags(rawValue: UInt32(bitPattern: arguments.integer(6, in: memory))))
        let hit = try world.trace(query, passing: arguments.integer(5, in: memory), among: layout, in: memory)
        try write(hit, at: try arguments.address(0, in: memory), in: &memory)
    }

    /// Writes a trace's result as `trace_t`.
    ///
    /// The fields are, by byte offset: 0 all in a solid, 4 starts in one, 8 the fraction, 12 the end, 24 the
    /// plane's normal, 36 its distance, 40 its type and 41 its sign bits, 44 the surface's flags, 48 the contents
    /// and 52 the entity's number. Without a plane its fields are zero.
    ///
    /// - Parameters:
    ///   - hit: The result.
    ///   - address: Where it goes.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason` when it doesn't all fit.
    func write(_ hit: ServerWorld.Hit, at address: VMAddress, in memory: inout VMMemory) throws(VMError.Reason) {
        let result = hit.result
        var bytes = ByteWriter()
        bytes.write(Int32(result.isAllSolid ? 1 : 0))
        bytes.write(Int32(result.startsInSolid ? 1 : 0))
        bytes.write(result.fraction)
        bytes.write(vector: result.endPosition)
        bytes.write(vector: result.plane?.normal ?? Vector3())
        bytes.write(result.plane?.distance ?? 0)
        bytes.write(bytes: [result.plane?.kind.rawValue ?? 0, result.plane?.signBits ?? 0, 0, 0])
        bytes.write(Int32(bitPattern: result.surfaceFlags.rawValue))
        bytes.write(Int32(bitPattern: result.contents.rawValue))
        bytes.write(hit.entity)
        try memory.writeBytes(bytes.bytes, at: address)
    }

    /// Lists the entities whose boxes touch a box (`SV_AreaEntities`).
    ///
    /// - Parameters:
    ///   - arguments: The box's corners, the list and its size.
    ///   - memory: The module's memory.
    ///   - world: The map and its entities.
    /// - Returns: The number of entities listed.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func listEntities(
        _ arguments: SystemCallArguments, in memory: inout VMMemory, world: borrowing ServerWorld
    ) throws(VMError.Reason) -> Int32 {
        let box = Bounds(
            minimum: try memory.vector(at: try arguments.address(0, in: memory)),
            maximum: try memory.vector(at: try arguments.address(1, in: memory)))
        let limit = max(arguments.count(3, in: memory), 0)
        let found = try world.entities(in: box, limit: limit, among: layout, in: memory)
        for _ in 0..<found.overflowCount { print("SV_AreaEntities: MAXCOUNT\n") }
        var bytes = ByteWriter()
        for number in found.numbers { bytes.write(Int32(number)) }
        try memory.writeBytes(bytes.bytes, at: try arguments.address(2, in: memory))
        return Int32(found.numbers.count)
    }
}

extension ByteWriter {
    /// Appends three floats.
    ///
    /// - Parameter vector: The vector.
    fileprivate mutating func write(vector: Vector3) {
        write(vector.x)
        write(vector.y)
        write(vector.z)
    }
}

extension Float {
    /// The number as C's `%f` writes it: six decimals.
    var sixDecimals: String {
        let scaled = (Double(self) * 1_000_000).rounded()
        let sign = scaled < 0 ? "-" : ""
        let whole = Int64(abs(scaled))
        let fraction = String(whole % 1_000_000)
        return sign + "\(whole / 1_000_000)." + String(repeating: "0", count: 6 - fraction.count) + fraction
    }
}
