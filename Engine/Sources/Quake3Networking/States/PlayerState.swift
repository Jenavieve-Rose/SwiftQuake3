// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// Everything a client is told about its own player (`playerState_t`, `q_shared.h`).
///
/// It is what movement is predicted from, so unlike an ``EntityState`` it is nearly exact. Messages send only what
/// changed, through ``MessageWriter/write(_:from:)``.
///
/// ```swift
/// var player = PlayerState()
/// player.statistics[0] = 100  // the original game's health
/// ```
public struct PlayerState: Equatable, Sendable {
    /// The server time of the last command that was run.
    public var commandTime: Int32 = 0

    /// The kind of movement, such as normal, dead or spectating (`pm_type`).
    public var movementType: Int32 = 0

    /// How far the view has swung while running.
    public var bobCycle: Int32 = 0

    /// Flags of the movement, such as ducked (`pm_flags`).
    public var movementFlags: Int32 = 0

    /// Milliseconds until a flag of the movement ends (`pm_time`).
    public var movementTime: Int32 = 0

    /// The player's place.
    public var origin = Vector3()

    /// The speed in units per second.
    public var velocity = Vector3()

    /// Milliseconds until the weapon can fire again.
    public var weaponTime: Int32 = 0

    /// How fast the player falls, in units per second squared.
    public var gravity: Int32 = 0

    /// The fastest the player can run, in units per second.
    public var speed: Int32 = 0

    /// What is added to a command's angles to get the view, so that the server can turn the player.
    public var deltaAngles = SIMD3<Int32>()

    /// The number of the entity the player stands on (`groundEntityNum`).
    public var groundEntity: Int32 = 0

    /// Milliseconds until the animation of the legs can change.
    public var legsTimer: Int32 = 0

    /// The animation of the legs (`legsAnim`).
    public var legsAnimation: Int32 = 0

    /// Milliseconds until the animation of the upper body can change.
    public var torsoTimer: Int32 = 0

    /// The animation of the upper body (`torsoAnim`).
    public var torsoAnimation: Int32 = 0

    /// The direction of the movement against the view, 0 to 7 (`movementDir`).
    public var movementDirection: Int32 = 0

    /// Where the grappling hook holds.
    public var grapplePoint = Vector3()

    /// Flags that the player's entity gets too (`eFlags`).
    public var entityFlags: Int32 = 0

    /// The number of events so far.
    ///
    /// Its lowest bit is the place of the next in ``events``.
    public var eventSequence: Int32 = 0

    /// The last two events of the movement.
    public var events = SIMD2<Int32>()

    /// More about each of the two (`eventParms`).
    public var eventParameters = SIMD2<Int32>()

    /// An event from elsewhere, such as a hit.
    public var externalEvent: Int32 = 0

    /// More about that event (`externalEventParm`).
    public var externalEventParameter: Int32 = 0

    /// When that event happened.
    ///
    /// Messages don't carry it.
    public var externalEventTime: Int32 = 0

    /// The player's number (`clientNum`).
    public var clientNumber: Int32 = 0

    /// The weapon in hand.
    public var weapon: Int32 = 0

    /// Whether the weapon is ready, firing, going up or going down (`weaponstate`).
    public var weaponState: Int32 = 0

    /// The view's angles in degrees (`viewangles`).
    public var viewAngles = Vector3()

    /// The height of the eyes above ``origin`` (`viewheight`).
    public var viewHeight: Int32 = 0

    /// A number that changes with each hit.
    public var damageEvent: Int32 = 0

    /// The direction of the hit, 255 for none.
    public var damageYaw: Int32 = 0

    /// The height of the hit's direction, 255 for none.
    public var damagePitch: Int32 = 0

    /// How hard the hit was.
    public var damageCount: Int32 = 0

    /// Numbers that start again with each life, such as health (`stats`).
    public var statistics = SIMD16<Int32>()

    /// Numbers that outlast a life, such as the score (`persistant`).
    public var persistent = SIMD16<Int32>()

    /// The time each powerup ends.
    public var powerups = SIMD16<Int32>()

    /// The rounds left for each weapon (`ammo`).
    public var ammunition = SIMD16<Int32>()

    /// A number for mods, which the original game left unused.
    public var generic1: Int32 = 0

    /// The sound the player makes all the time, or 0.
    public var loopSound: Int32 = 0

    /// The number of the jump pad the player is on (`jumppad_ent`).
    public var jumpPadEntity: Int32 = 0

    /// The delay to the server in milliseconds.
    ///
    /// The server fills it in for its game; messages don't carry it.
    public var ping: Int32 = 0

    /// A count of movements (`pmove_framecount`).
    ///
    /// Messages don't carry it.
    public var movementFrameCount: Int32 = 0

    /// The count when the player last touched a jump pad (`jumppad_frame`).
    ///
    /// Messages don't carry it.
    public var jumpPadFrame: Int32 = 0

    /// The number of events that the player's entity has shown.
    ///
    /// Messages don't carry it.
    public var entityEventSequence: Int32 = 0

    /// Creates a state with every field zero, which is what a client's first one is sent as a change from.
    public init() {}
}
