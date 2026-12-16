// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The size of a `trace_t` in a module's memory.
    static let traceSize = 56

    /// Answers the cgame's calls of the collision map (`CL_CgameSystemCalls`, `cl_cgame.c`, and `cm_test.c`,
    /// `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError.drop(_:)` for a missing map or a bad model; `VMError.Reason` for an address outside
    ///   the memory.
    func performCollisionCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .loadMap:
            let path = try arguments.string(0, in: memory)
            try world.load(path, from: files)
            sound.loadWorld(path)
        case .inlineModelCount: return Int32(world.map?.modelCount ?? 0)
        case .inlineModel:
            let number = arguments.integer(0, in: memory)
            guard let map = world.map, number >= 0, Int(number) < map.modelCount else {
                throw EngineError.drop("CM_InlineModel: bad number")
            }
            return number
        case .temporaryBox, .temporaryCapsule:
            let bounds = Bounds(
                minimum: try memory.vector(at: try arguments.address(0, in: memory)),
                maximum: try memory.vector(at: try arguments.address(1, in: memory)))
            return world.temporaryBox(bounds, isCapsule: call == .temporaryCapsule)
        case .pointContents:
            let map = try loadedMap()
            let point = try memory.vector(at: try arguments.address(0, in: memory))
            return Int32(
                bitPattern: map.contents(at: point, in: try world.model(arguments.integer(1, in: memory))).rawValue)
        case .transformedPointContents:
            let map = try loadedMap()
            let point = try memory.vector(at: try arguments.address(0, in: memory))
            let placement = try placement(origin: 2, angles: 3, of: arguments, in: memory)
            let model = try world.model(arguments.integer(1, in: memory))
            return Int32(bitPattern: map.contents(at: point, in: model, placement: placement).rawValue)
        case .boxTrace, .capsuleTrace, .transformedBoxTrace, .transformedCapsuleTrace:
            try trace(call, arguments, in: &memory)
        default: break
        }
        return 0
    }

    /// Returns the loaded map.
    ///
    /// - Returns: The map.
    /// - Throws: `EngineError.drop(_:)` when the cgame hasn't loaded one, as `CM_ClipHandleToModel` stops then.
    private func loadedMap() throws(EngineError) -> CollisionMap {
        guard let map = world.map else { throw .drop("CM_ClipHandleToModel: bad handle 0") }
        return map
    }

    /// Reads a model's place from two arguments.
    ///
    /// - Parameters:
    ///   - origin: The index of the origin's argument.
    ///   - angles: The index of the angles' argument.
    ///   - arguments: The call's arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The place.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func placement(
        origin: Int, angles: Int, of arguments: SystemCallArguments, in memory: borrowing VMMemory
    ) throws(VMError.Reason) -> ModelPlacement {
        let turn = try memory.vector(at: try arguments.address(angles, in: memory))
        return ModelPlacement(
            origin: try memory.vector(at: try arguments.address(origin, in: memory)),
            angles: Angles(pitch: turn.x, yaw: turn.y, roll: turn.z))
    }

    /// Traces a box or a capsule and writes the result (`CM_BoxTrace`, `CM_TransformedBoxTrace`, `cm_trace.c`).
    ///
    /// The arguments are the result, the start, the end, the box's corners (either may be 0 for a point), the
    /// model and the mask, then for a transformed trace the model's origin and angles. The result's entity number
    /// is 0, as id's cleared trace leaves it.
    ///
    /// - Parameters:
    ///   - call: The trace call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Throws: `EngineError.drop(_:)` for a bad model; `VMError.Reason` for an address outside the memory.
    private func trace(_ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory) throws {
        let map = try loadedMap()
        func corner(_ index: Int) throws(VMError.Reason) -> Vector3 {
            guard let address = arguments.optionalAddress(index, in: memory) else { return Vector3() }
            return try memory.vector(at: address)
        }
        var query = TraceQuery(
            start: try memory.vector(at: try arguments.address(1, in: memory)),
            end: try memory.vector(at: try arguments.address(2, in: memory)),
            box: Bounds(minimum: try corner(3), maximum: try corner(4)),
            shape: call == .boxTrace || call == .transformedBoxTrace ? .box : .capsule,
            mask: ContentFlags(rawValue: UInt32(bitPattern: arguments.integer(6, in: memory))),
            model: try world.model(arguments.integer(5, in: memory)))
        if call == .transformedBoxTrace || call == .transformedCapsuleTrace {
            query.placement = try placement(origin: 7, angles: 8, of: arguments, in: memory)
        }
        let result = map.trace(query, using: &world.workspace)
        try memory.writeBytes(result.layoutBytes(entity: 0), at: try arguments.address(0, in: memory))
    }
}

extension TraceResult {
    /// Returns the result as the 56 bytes of a `trace_t`: whether it was all and started solid, the fraction, the end,
    /// the plane's normal, distance, kind and sign bits, the surface flags, the contents and the entity.
    ///
    /// - Parameter entity: The number of the entity hit.
    /// - Returns: The bytes.
    func layoutBytes(entity: Int32) -> [UInt8] {
        var bytes = ByteWriter()
        bytes.write(Int32(isAllSolid ? 1 : 0))
        bytes.write(Int32(startsInSolid ? 1 : 0))
        bytes.write(fraction)
        for value in [endPosition.x, endPosition.y, endPosition.z] { bytes.write(value) }
        let normal = plane?.normal ?? Vector3()
        for value in [normal.x, normal.y, normal.z] { bytes.write(value) }
        bytes.write(plane?.distance ?? 0)
        bytes.write(bytes: [plane?.kind.rawValue ?? 0, plane?.signBits ?? 0, 0, 0])
        bytes.write(Int32(bitPattern: surfaceFlags.rawValue))
        bytes.write(Int32(bitPattern: contents.rawValue))
        bytes.write(entity)
        return bytes.bytes
    }
}
