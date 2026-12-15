// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension SharedEntityNumber {
    /// The number's place in a bytecode module's `sharedEntity_t`, in bytes from the entity's start.
    var place: Int32 {
        switch self {
        case .number: 0
        case .modelIndex: 160
        case .solid: 176
        case .generic1: 204
        case .isLinked: 416
        case .linkCount: 420
        case .flags: 424
        case .singleClient: 428
        case .isMapModel: 432
        case .contents: 460
        case .owner: 512
        }
    }
}

extension SharedEntityVector {
    /// The vector's place in a bytecode module's `sharedEntity_t`, in bytes from the entity's start.
    var place: Int32 {
        switch self {
        case .stateOrigin: 92
        case .stateOrigin2: 104
        case .minimums: 436
        case .maximums: 448
        case .worldMinimums: 464
        case .worldMaximums: 476
        case .origin: 488
        case .angles: 500
        }
    }
}

/// The memory of a bytecode game module, read where the module said its entities and players are
/// (`SV_GentityNum` and `SV_GameClientNum`, `sv_game.c`).
///
/// A handle is the address of the entity's or the player's first byte. The module can give any layout, so finding an
/// entity or a player checks that the whole of it is inside the memory.
extension VMMemory: GameState {
    /// The size of the part of an entity that the server and the module share, in bytes (`sharedEntity_t`).
    static let sharedEntitySize = 516

    /// The size of a player's state in bytes (`playerState_t`, `q_shared.h`).
    static let playerStateSize = 468

    /// Where a player state's `ping` is, in bytes from its start.
    static let pingPlace: Int32 = 452

    /// Returns the address of an entity, at the place `layout` gives (`SV_GentityNum`).
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - layout: Where the module said its entities are.
    /// - Returns: The handle: the address of the entity's first byte.
    /// - Throws: `GameStateError` with the start of the entities when the number is out of range or the shared part
    ///   isn't all inside the memory.
    public func entity(_ number: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        guard 0..<EntityState.maximumCount ~= number else { throw GameStateError(place: layout.entityStart) }
        return try handle(number, from: layout.entityStart, stride: layout.entityStride, size: Self.sharedEntitySize)
    }

    /// Returns the address of a client's player state, at the place `layout` gives (`SV_GameClientNum`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Where the module said its players are.
    /// - Returns: The handle: the address of the state's first byte.
    /// - Throws: `GameStateError` with the start of the players when the number is out of range or the state isn't
    ///   all inside the memory.
    public func player(_ client: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        guard 0..<ServerVariables.clientLimit ~= client else { throw GameStateError(place: layout.playerStart) }
        return try handle(client, from: layout.playerStart, stride: layout.playerStride, size: Self.playerStateSize)
    }

    /// Returns the address of an item of an array in the memory, checking that all of it is inside.
    ///
    /// - Parameters:
    ///   - index: The item's index.
    ///   - start: The address of item 0.
    ///   - stride: The distance between two items in bytes.
    ///   - size: How many bytes of the item must be inside the memory.
    /// - Returns: The handle of the item's first byte.
    /// - Throws: ``GameStateError`` with `start` when the address is zero or less, or any of the bytes is outside.
    private func handle(
        _ index: Int, from start: Int32, stride: Int32, size: Int
    ) throws(GameStateError) -> GameEntityHandle {
        let offset = Int64(stride) * Int64(index) + Int64(start)
        guard let place = Int32(exactly: offset), place > 0 else { throw GameStateError(place: start) }
        do { try withSpan(at: VMAddress(rawValue: place), count: size) { _ in } } catch {
            throw GameStateError(place: start)
        }
        return GameEntityHandle(rawValue: place)
    }

    /// Returns a number of an entity, read at its place in `sharedEntity_t`.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's address.
    /// - Returns: The number.
    public func number(_ field: SharedEntityNumber, at entity: GameEntityHandle) -> Int32 {
        readInt32(at: entity.rawValue &+ field.place)
    }

    /// Writes a number of an entity at its place in `sharedEntity_t`.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's address.
    ///   - value: The number.
    public mutating func setNumber(_ field: SharedEntityNumber, at entity: GameEntityHandle, to value: Int32) {
        writeInt32(value, at: entity.rawValue &+ field.place)
    }

    /// Returns a vector of an entity, read at its place in `sharedEntity_t`.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's address.
    /// - Returns: The vector.
    public func vector(_ field: SharedEntityVector, at entity: GameEntityHandle) -> Vector3 {
        stateVector(at: entity.rawValue &+ field.place)
    }

    /// Writes a vector of an entity at its place in `sharedEntity_t`.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's address.
    ///   - value: The vector.
    public mutating func setVector(_ field: SharedEntityVector, at entity: GameEntityHandle, to value: Vector3) {
        let place = entity.rawValue &+ field.place
        for (index, number) in [value.x, value.y, value.z].enumerated() {
            writeInt32(Int32(bitPattern: number.bitPattern), at: place &+ 4 &* Int32(index))
        }
    }

    /// Returns the part of an entity that clients get, read in the order of `entityState_t`.
    ///
    /// - Parameter entity: The entity's address.
    /// - Returns: The state.
    public func entityState(at entity: GameEntityHandle) -> EntityState {
        EntityState(at: VMAddress(rawValue: entity.rawValue), in: self)
    }

    /// Returns a player's state, read in the order of `playerState_t`.
    ///
    /// - Parameter player: The state's address.
    /// - Returns: The state.
    public func playerState(at player: GameEntityHandle) -> PlayerState {
        PlayerState(at: VMAddress(rawValue: player.rawValue), in: self)
    }

    /// Writes a player's ping at its place in `playerState_t`.
    ///
    /// - Parameters:
    ///   - ping: The time in milliseconds.
    ///   - player: The state's address.
    public mutating func setPing(_ ping: Int32, at player: GameEntityHandle) {
        writeInt32(ping, at: player.rawValue &+ Self.pingPlace)
    }

    /// Returns three floats in a row, as their bits are stored.
    ///
    /// - Parameter place: The address of the first.
    /// - Returns: The vector.
    func stateVector(at place: Int32) -> Vector3 {
        Vector3(stateFloat(at: place), stateFloat(at: place &+ 4), stateFloat(at: place &+ 8))
    }

    /// Returns a float, as its bits are stored.
    ///
    /// - Parameter place: Its address.
    /// - Returns: The float.
    private func stateFloat(at place: Int32) -> Float { Float(bitPattern: UInt32(bitPattern: readInt32(at: place))) }

    /// Returns a trajectory in the order of `trajectory_t` (`q_shared.h`).
    ///
    /// - Parameter place: Its address.
    /// - Returns: The trajectory.
    fileprivate func trajectory(at place: Int32) -> Trajectory {
        var trajectory = Trajectory()
        trajectory.kind = readInt32(at: place)
        trajectory.time = readInt32(at: place &+ 4)
        trajectory.duration = readInt32(at: place &+ 8)
        trajectory.base = stateVector(at: place &+ 12)
        trajectory.delta = stateVector(at: place &+ 24)
        return trajectory
    }
}

extension EntityState {
    /// Reads what clients are told about an entity from the game module's memory.
    ///
    /// - Parameters:
    ///   - entity: The entity's address.
    ///   - memory: The module's memory.
    init(at entity: VMAddress, in memory: borrowing VMMemory) {
        let start = entity.rawValue
        self.init(number: memory.readInt32(at: start))
        entityType = memory.readInt32(at: start &+ 4)
        entityFlags = memory.readInt32(at: start &+ 8)
        position = memory.trajectory(at: start &+ 12)
        rotation = memory.trajectory(at: start &+ 48)
        time = memory.readInt32(at: start &+ 84)
        time2 = memory.readInt32(at: start &+ 88)
        origin = memory.stateVector(at: start &+ 92)
        origin2 = memory.stateVector(at: start &+ 104)
        angles = memory.stateVector(at: start &+ 116)
        angles2 = memory.stateVector(at: start &+ 128)
        otherEntity = memory.readInt32(at: start &+ 140)
        otherEntity2 = memory.readInt32(at: start &+ 144)
        groundEntity = memory.readInt32(at: start &+ 148)
        constantLight = memory.readInt32(at: start &+ 152)
        loopSound = memory.readInt32(at: start &+ 156)
        modelIndex = memory.readInt32(at: start &+ 160)
        modelIndex2 = memory.readInt32(at: start &+ 164)
        clientNumber = memory.readInt32(at: start &+ 168)
        frame = memory.readInt32(at: start &+ 172)
        solid = memory.readInt32(at: start &+ 176)
        event = memory.readInt32(at: start &+ 180)
        eventParameter = memory.readInt32(at: start &+ 184)
        powerups = memory.readInt32(at: start &+ 188)
        weapon = memory.readInt32(at: start &+ 192)
        legsAnimation = memory.readInt32(at: start &+ 196)
        torsoAnimation = memory.readInt32(at: start &+ 200)
        generic1 = memory.readInt32(at: start &+ 204)
    }
}

extension GameState where Self: ~Copyable {
    /// Returns the handle of an entity, as a fault of the bytecode when there is none.
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - layout: Where a bytecode module keeps its entities.
    /// - Returns: The handle.
    /// - Throws: `VMError.Reason.invalidAddress` when the module has no such entity.
    func entityHandle(_ number: Int, in layout: GameStateLayout) throws(VMError.Reason) -> GameEntityHandle {
        do { return try entity(number, in: layout) } catch { throw .invalidAddress(error.place) }
    }

    /// Returns the handle of a client's player state, as a fault of the bytecode when there is none.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Where a bytecode module keeps its players.
    /// - Returns: The handle.
    /// - Throws: `VMError.Reason.invalidAddress` when the module has no such player.
    func playerHandle(_ client: Int, in layout: GameStateLayout) throws(VMError.Reason) -> GameEntityHandle {
        do { return try player(client, in: layout) } catch { throw .invalidAddress(error.place) }
    }
}
