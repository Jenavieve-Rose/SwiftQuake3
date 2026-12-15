// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension LoadedGame: GameState {
    /// Returns the handle of an entity.
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - layout: Where a bytecode module said its entities are.
    /// - Returns: The handle.
    /// - Throws: `GameStateError` when there is no such entity.
    func entity(_ number: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        switch self {
        case .bytecode(let machine): try machine.entity(number, in: layout)
        case .native(let game): try game.entity(number, in: layout)
        }
    }

    /// Returns the handle of a client's player state.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Where a bytecode module said its players are.
    /// - Returns: The handle.
    /// - Throws: `GameStateError` when there is no such player.
    func player(_ client: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        switch self {
        case .bytecode(let machine): try machine.player(client, in: layout)
        case .native(let game): try game.player(client, in: layout)
        }
    }

    /// Returns a number the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's handle.
    /// - Returns: The number.
    func number(_ field: SharedEntityNumber, at entity: GameEntityHandle) -> Int32 {
        switch self {
        case .bytecode(let machine): machine.number(field, at: entity)
        case .native(let game): game.number(field, at: entity)
        }
    }

    /// Changes a number the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's handle.
    ///   - value: The new number.
    mutating func setNumber(_ field: SharedEntityNumber, at entity: GameEntityHandle, to value: Int32) {
        change({ $0.setNumber(field, at: entity, to: value) }, { $0.setNumber(field, at: entity, to: value) })
    }

    /// Returns a vector the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's handle.
    /// - Returns: The vector.
    func vector(_ field: SharedEntityVector, at entity: GameEntityHandle) -> Vector3 {
        switch self {
        case .bytecode(let machine): machine.vector(field, at: entity)
        case .native(let game): game.vector(field, at: entity)
        }
    }

    /// Changes a vector the server shares with an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's handle.
    ///   - value: The new vector.
    mutating func setVector(_ field: SharedEntityVector, at entity: GameEntityHandle, to value: Vector3) {
        change({ $0.setVector(field, at: entity, to: value) }, { $0.setVector(field, at: entity, to: value) })
    }

    /// Returns the part of an entity that clients get.
    ///
    /// - Parameter entity: The entity's handle.
    /// - Returns: The state.
    func entityState(at entity: GameEntityHandle) -> EntityState {
        switch self {
        case .bytecode(let machine): machine.entityState(at: entity)
        case .native(let game): game.entityState(at: entity)
        }
    }

    /// Returns a client's player state.
    ///
    /// - Parameter player: The player's handle.
    /// - Returns: The state.
    func playerState(at player: GameEntityHandle) -> PlayerState {
        switch self {
        case .bytecode(let machine): machine.playerState(at: player)
        case .native(let game): game.playerState(at: player)
        }
    }

    /// Changes a client's ping.
    ///
    /// - Parameters:
    ///   - ping: The time in milliseconds.
    ///   - player: The player's handle.
    mutating func setPing(_ ping: Int32, at player: GameEntityHandle) {
        change({ $0.setPing(ping, at: player) }, { $0.setPing(ping, at: player) })
    }
}
