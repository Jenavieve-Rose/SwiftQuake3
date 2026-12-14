// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// What a client is told about one thing in the world (`entityState_t`, `q_shared.h`).
///
/// Different kinds of entity use the fields for different things; the game modules decide. Messages send only what
/// changed since a state the client already has, through ``MessageWriter/write(_:from:isForced:)``.
///
/// ```swift
/// var door = EntityState(number: 64)
/// door.modelIndex = 3
/// ```
public struct EntityState: Equatable, Sendable {
    /// The number of entities a server can have (`MAX_GENTITIES`, `q_shared.h`).
    public static let maximumCount = 1024

    /// The entity's index, which no field table holds because it comes before the changes.
    public var number: Int32

    /// The kind of entity (`eType`).
    public var entityType: Int32 = 0

    /// Flags for the client, such as dead or firing (`eFlags`).
    public var entityFlags: Int32 = 0

    /// Where it is (`pos`).
    public var position = Trajectory()

    /// How it is turned (`apos`).
    public var rotation = Trajectory()

    /// A time with a meaning of the entity's kind.
    public var time: Int32 = 0

    /// A second time.
    public var time2: Int32 = 0

    /// A place with a meaning of the entity's kind.
    public var origin = Vector3()

    /// A second place.
    public var origin2 = Vector3()

    /// Angles with a meaning of the entity's kind.
    public var angles = Vector3()

    /// More angles.
    ///
    /// A player's movement direction is in the second.
    public var angles2 = Vector3()

    /// The number of another entity that has to do with this one (`otherEntityNum`).
    public var otherEntity: Int32 = 0

    /// The number of a second one (`otherEntityNum2`).
    public var otherEntity2: Int32 = 0

    /// The number of the entity it stands on (`groundEntityNum`).
    public var groundEntity: Int32 = 0

    /// Light it gives off: red, green, blue and strength, a byte each from the lowest.
    public var constantLight: Int32 = 0

    /// The sound it makes all the time, or 0.
    public var loopSound: Int32 = 0

    /// Its model, or the number of an inline model of the map.
    public var modelIndex: Int32 = 0

    /// A second model.
    public var modelIndex2: Int32 = 0

    /// The player it belongs to or shows (`clientNum`).
    public var clientNumber: Int32 = 0

    /// The frame of its animation.
    public var frame: Int32 = 0

    /// Its size in a packed form, for the client's prediction.
    public var solid: Int32 = 0

    /// Something that happened, such as a footstep.
    ///
    /// Two more bits change so that a repeat is noticed.
    public var event: Int32 = 0

    /// More about the event (`eventParm`).
    public var eventParameter: Int32 = 0

    /// The powerups a player has, a bit each.
    public var powerups: Int32 = 0

    /// The weapon in hand.
    public var weapon: Int32 = 0

    /// The animation of a player's legs (`legsAnim`).
    public var legsAnimation: Int32 = 0

    /// The animation of a player's upper body (`torsoAnim`).
    public var torsoAnimation: Int32 = 0

    /// A number for mods, which the original game left unused.
    public var generic1: Int32 = 0

    /// Creates a state with every field zero, which is what baselines are sent as a change from.
    ///
    /// - Parameter number: The entity's index.
    public init(number: Int32 = 0) {
        self.number = number
    }
}
