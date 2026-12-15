// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Networking

extension NativeGame: GameState {
    /// Returns the handle of an entity: its number.
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - layout: Not used: the native module's entities are Swift values.
    /// - Returns: The handle.
    /// - Throws: ``GameStateError`` with the number when there is no such entity.
    public func entity(_ number: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        guard entities.indices ~= number, let place = Int32(exactly: number) else {
            throw GameStateError(place: Int32(clamping: number))
        }
        return GameEntityHandle(rawValue: place)
    }

    /// Returns the handle of a client's player state: the client's number.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Not used.
    /// - Returns: The handle.
    /// - Throws: ``GameStateError`` with the number when there is no such client slot.
    public func player(_ client: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        guard clients.indices ~= client, let place = Int32(exactly: client) else {
            throw GameStateError(place: Int32(clamping: client))
        }
        return GameEntityHandle(rawValue: place)
    }

    /// Returns a number the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's handle.
    /// - Returns: The number; a Boolean is 0 or 1.
    public func number(_ field: SharedEntityNumber, at entity: GameEntityHandle) -> Int32 {
        let entity = entities[Int(entity.rawValue)]
        switch field {
        case .number: return entity.state.number
        case .modelIndex: return entity.state.modelIndex
        case .solid: return entity.state.solid
        case .generic1: return entity.state.generic1
        case .isLinked: return entity.shared.isLinked ? 1 : 0
        case .linkCount: return entity.shared.linkCount
        case .flags: return entity.shared.serverFlags.rawValue
        case .singleClient: return entity.shared.singleClient
        case .isMapModel: return entity.shared.isMapModel ? 1 : 0
        case .contents: return entity.shared.contents
        case .owner: return entity.shared.owner
        }
    }

    /// Changes a number the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's handle.
    ///   - value: The new number; any but 0 is true for a Boolean.
    public mutating func setNumber(_ field: SharedEntityNumber, at entity: GameEntityHandle, to value: Int32) {
        let index = Int(entity.rawValue)
        switch field {
        case .number: entities[index].state.number = value
        case .modelIndex: entities[index].state.modelIndex = value
        case .solid: entities[index].state.solid = value
        case .generic1: entities[index].state.generic1 = value
        case .isLinked: entities[index].shared.isLinked = value != 0
        case .linkCount: entities[index].shared.linkCount = value
        case .flags: entities[index].shared.serverFlags = ServerEntityFlags(rawValue: value)
        case .singleClient: entities[index].shared.singleClient = value
        case .isMapModel: entities[index].shared.isMapModel = value != 0
        case .contents: entities[index].shared.contents = value
        case .owner: entities[index].shared.owner = value
        }
    }

    /// Returns a vector the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's handle.
    /// - Returns: The vector.
    public func vector(_ field: SharedEntityVector, at entity: GameEntityHandle) -> Vector3 {
        let entity = entities[Int(entity.rawValue)]
        switch field {
        case .stateOrigin: return entity.state.origin
        case .stateOrigin2: return entity.state.origin2
        case .minimums: return entity.shared.minimums
        case .maximums: return entity.shared.maximums
        case .worldMinimums: return entity.shared.worldMinimums
        case .worldMaximums: return entity.shared.worldMaximums
        case .origin: return entity.shared.origin
        case .angles: return entity.shared.angles
        }
    }

    /// Changes a vector the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's handle.
    ///   - value: The new vector.
    public mutating func setVector(_ field: SharedEntityVector, at entity: GameEntityHandle, to value: Vector3) {
        let index = Int(entity.rawValue)
        switch field {
        case .stateOrigin: entities[index].state.origin = value
        case .stateOrigin2: entities[index].state.origin2 = value
        case .minimums: entities[index].shared.minimums = value
        case .maximums: entities[index].shared.maximums = value
        case .worldMinimums: entities[index].shared.worldMinimums = value
        case .worldMaximums: entities[index].shared.worldMaximums = value
        case .origin: entities[index].shared.origin = value
        case .angles: entities[index].shared.angles = value
        }
    }

    /// Returns the part of an entity that clients get.
    ///
    /// - Parameter entity: The entity's handle.
    /// - Returns: The state.
    public func entityState(at entity: GameEntityHandle) -> EntityState { entities[Int(entity.rawValue)].state }

    /// Returns a client's player state.
    ///
    /// - Parameter player: The client's handle.
    /// - Returns: The state.
    public func playerState(at player: GameEntityHandle) -> PlayerState { clients[Int(player.rawValue)].playerState }

    /// Changes a client's ping.
    ///
    /// - Parameters:
    ///   - ping: The time in milliseconds.
    ///   - player: The client's handle.
    public mutating func setPing(_ ping: Int32, at player: GameEntityHandle) {
        clients[Int(player.rawValue)].playerState.ping = ping
    }
}
