// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation
public import Quake3Networking

/// A type that holds a game module's entities and players where the server can read and change what they share
/// with it (`sharedEntity_t` and `playerState_t`, `g_public.h`).
///
/// The server links entities into its world, traces against them and builds snapshots from them, all through this
/// protocol (design doc D-5, the owner's call of 14 December 2026). The memory of a bytecode module conforms, reading
/// at the places the module gave in `trap_LocateGameData`; the native module conforms with its own Swift values.
/// Either way the server first finds an entity or a player, which checks that it exists, and then reads and writes
/// its fields through the handle it got.
///
/// ```swift
/// let door = try game.entity(64, in: layout)
/// let isLinked = game.number(.isLinked, at: door) != 0
/// ```
public protocol GameState: ~Copyable {
    /// Returns the handle of an entity.
    ///
    /// - Parameters:
    ///   - number: The entity's number, from 0 to `EntityState.maximumCount` - 1.
    ///   - layout: Where a bytecode module said its entities are; the native module has no use for it.
    /// - Returns: The handle.
    /// - Throws: ``GameStateError`` when there is no such entity, or it isn't all in the module's memory.
    func entity(_ number: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle

    /// Returns the handle of a client's player state.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Where a bytecode module said its players are; the native module has no use for it.
    /// - Returns: The handle.
    /// - Throws: ``GameStateError`` when there is no such player, or it isn't all in the module's memory.
    func player(_ client: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle

    /// Returns a number of an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity.
    /// - Returns: The number; a Boolean field is 0 or 1.
    func number(_ field: SharedEntityNumber, at entity: GameEntityHandle) -> Int32

    /// Changes a number of an entity.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity.
    ///   - value: The new number; a Boolean field is 0 or 1.
    mutating func setNumber(_ field: SharedEntityNumber, at entity: GameEntityHandle, to value: Int32)

    /// Returns a vector of an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity.
    /// - Returns: The vector.
    func vector(_ field: SharedEntityVector, at entity: GameEntityHandle) -> Vector3

    /// Changes a vector of an entity.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity.
    ///   - value: The new vector.
    mutating func setVector(_ field: SharedEntityVector, at entity: GameEntityHandle, to value: Vector3)

    /// Returns the part of an entity that clients get (`entityState_t`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: Its state.
    func entityState(at entity: GameEntityHandle) -> EntityState

    /// Returns a player's state (`playerState_t`).
    ///
    /// - Parameter player: The player, from ``player(_:in:)``.
    /// - Returns: The state.
    func playerState(at player: GameEntityHandle) -> PlayerState

    /// Writes the round-trip time the server measured for a player's client (`SV_CalcPings`, `sv_main.c`).
    ///
    /// - Parameters:
    ///   - ping: The time in milliseconds.
    ///   - player: The player, from ``player(_:in:)``.
    mutating func setPing(_ ping: Int32, at player: GameEntityHandle)
}

extension GameState where Self: ~Copyable {
    /// Returns the box of an entity, seen from its origin (`r.mins` and `r.maxs`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: The box.
    public func box(of entity: GameEntityHandle) -> Bounds {
        Bounds(minimum: vector(.minimums, at: entity), maximum: vector(.maximums, at: entity))
    }

    /// Returns what an entity is made of (`r.contents`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: The contents.
    public func contents(of entity: GameEntityHandle) -> ContentFlags {
        ContentFlags(rawValue: UInt32(bitPattern: number(.contents, at: entity)))
    }

    /// Returns what the server has to do differently for an entity (`r.svFlags`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: The flags.
    public func flags(of entity: GameEntityHandle) -> ServerEntityFlags {
        ServerEntityFlags(rawValue: number(.flags, at: entity))
    }
}

/// An entity or a player that a ``GameState`` has found.
///
/// It is the address of the first byte for a bytecode module, and the number for the native module. Only the state
/// that made it can read it, and only until the module changes where its data is.
public struct GameEntityHandle: Hashable, Sendable {
    /// The address or the number.
    public let rawValue: Int32

    /// Creates a handle.
    ///
    /// - Parameter rawValue: The address or the number.
    public init(rawValue: Int32) { self.rawValue = rawValue }
}

/// Where a bytecode module keeps its entities and its players (`SV_LocateGameData`, `sv_game.c`).
///
/// The module's own data follows the shared part of each entity and the state of each player, so only it knows how
/// far apart they are, and it can say anything: a ``GameState`` checks before it hands out a handle. The native
/// module keeps Swift values and ignores the layout.
///
/// ```swift
/// layout = GameStateLayout(entityStart: start, entityStride: 840, entityCount: 64)
/// ```
public struct GameStateLayout: Equatable, Sendable {
    /// The address of entity 0.
    public var entityStart: Int32

    /// The distance between two entities in bytes.
    public var entityStride: Int32

    /// How many entities the module uses at the moment, from entity 0 (`num_entities`).
    public var entityCount: Int

    /// The address of client 0's player state.
    public var playerStart: Int32

    /// The distance between two clients' player states in bytes.
    public var playerStride: Int32

    /// Creates a layout.
    ///
    /// - Parameters:
    ///   - entityStart: The address of entity 0.
    ///   - entityStride: The distance between two entities in bytes.
    ///   - entityCount: How many entities are in use.
    ///   - playerStart: The address of client 0's player state.
    ///   - playerStride: The distance between two players in bytes.
    public init(
        entityStart: Int32 = 0, entityStride: Int32 = 0, entityCount: Int = 0, playerStart: Int32 = 0,
        playerStride: Int32 = 0
    ) {
        self.entityStart = entityStart
        self.entityStride = entityStride
        self.entityCount = entityCount
        self.playerStart = playerStart
        self.playerStride = playerStride
    }
}

/// The error of a ``GameState`` asked for an entity or a player it doesn't have.
public struct GameStateError: Error, Equatable, Sendable {
    /// The address the server would have read for a bytecode module, or the number for the native module.
    public let place: Int32

    /// Creates the error.
    ///
    /// - Parameter place: The address or the number.
    public init(place: Int32) { self.place = place }
}

/// A number in an entity that the server and the game module share (`sharedEntity_t`, `g_public.h`).
///
/// Only what the server uses is here; ``GameState/entityState(at:)`` reads the part that clients get.
public enum SharedEntityNumber: CaseIterable, Sendable {
    /// The entity's index (`s.number`).
    case number

    /// Its model, or the number of an inline model of the map (`s.modelindex`).
    case modelIndex

    /// Its size in a packed form, for the client's prediction (`s.solid`).
    case solid

    /// A number the game uses as it likes; for a portal, the distance beyond which clients don't see through it
    /// (`s.generic1`).
    case generic1

    /// Whether it is in the world, 0 or 1 (`r.linked`).
    case isLinked

    /// How often it was put there (`r.linkcount`).
    case linkCount

    /// What the server has to do differently for it, as ``ServerEntityFlags`` (`r.svFlags`).
    case flags

    /// The client, or the clients as bits, that some flags are about (`r.singleClient`).
    case singleClient

    /// Whether its shape is an inline model of the map, 0 or 1 (`r.bmodel`).
    case isMapModel

    /// What it is made of, as `ContentFlags` (`r.contents`).
    case contents

    /// The entity that fired it or owns it (`r.ownerNum`).
    case owner
}

/// A vector in an entity that the server and the game module share (`sharedEntity_t`, `g_public.h`).
public enum SharedEntityVector: CaseIterable, Sendable {
    /// Where clients are told it is (`s.origin`).
    case stateOrigin

    /// A second place clients are told of; for a portal, its camera (`s.origin2`).
    case stateOrigin2

    /// The lowest corner of its box, seen from its origin (`r.mins`).
    case minimums

    /// The highest corner (`r.maxs`).
    case maximums

    /// The lowest corner of the space it takes up in the world (`r.absmin`).
    case worldMinimums

    /// The highest corner (`r.absmax`).
    case worldMaximums

    /// Where it is for collision (`r.currentOrigin`).
    case origin

    /// How it is turned for collision (`r.currentAngles`).
    case angles
}
