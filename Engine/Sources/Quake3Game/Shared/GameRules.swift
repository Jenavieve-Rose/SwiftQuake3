// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets

/// Numbers that the game's rules share with clients' prediction (`bg_public.h`, `bg_local.h`, `q_shared.h`).
///
/// They are id's own values. Changing one breaks prediction against the retail client game.
///
/// ```swift
/// player.gravity = GameRules.defaultGravity
/// player.viewHeight = GameRules.standingViewHeight
/// ```
public enum GameRules {
    /// The number of the entity that stands for nothing, such as no ground (`ENTITYNUM_NONE`).
    public static let noEntity: Int32 = 1023

    /// The number of the entity that stands for the map itself (`ENTITYNUM_WORLD`).
    public static let worldEntity: Int32 = 1022

    /// The gravity of a level that doesn't set one, in units a second each second (`DEFAULT_GRAVITY`).
    public static let defaultGravity: Int32 = 800

    /// The health at or below which a body is torn apart (`GIB_HEALTH`).
    public static let gibHealth: Int32 = -40

    /// The bottom of a player's box below its origin (`MINS_Z`).
    public static let boxBottom: Int32 = -24

    /// The eyes' height above the origin of a player standing (`DEFAULT_VIEWHEIGHT`).
    public static let standingViewHeight: Int32 = 26

    /// The eyes' height above the origin of a player crouching (`CROUCH_VIEWHEIGHT`).
    public static let crouchingViewHeight: Int32 = 12

    /// The eyes' height above the origin of a dead player (`DEAD_VIEWHEIGHT`).
    public static let deadViewHeight: Int32 = -16

    /// The steepest ground a player can walk on, as the least upward part of its normal (`MIN_WALK_NORMAL`).
    public static let walkableSlope: Float = 0.7

    /// The highest step a player walks up, in units (`STEPSIZE`).
    public static let stepHeight: Float = 18

    /// The upward speed of a jump, in units a second (`JUMP_VELOCITY`).
    public static let jumpSpeed: Float = 270

    /// How long the legs play a landing, in milliseconds (`TIMER_LAND`).
    public static let landingTime: Int32 = 130

    /// How long the torso plays a taunt, in milliseconds (`TIMER_GESTURE`).
    public static let gestureTime: Int32 = 34 * 66 + 50

    /// How much more than the speed into a surface is taken off, so that sliding doesn't stick (`OVERCLIP`).
    public static let overclip: Float = 1.001

    /// How many events a player state keeps until they are sent (`MAX_PS_EVENTS`).
    public static let playerEventCount: Int32 = 2

    /// The bits of `PlayerState.movementFrameCount` (`PS_PMOVEFRAMECOUNTBITS`).
    public static let movementFrameCountBits: Int32 = 6
}

extension ContentFlags {
    /// What a player's box is stopped by (`MASK_PLAYERSOLID`).
    public static let playerSolid: ContentFlags = [.solid, .playerClip, .body]

    /// What a dead player's box is stopped by: bodies are passed through (`MASK_DEADSOLID`).
    public static let deadSolid: ContentFlags = [.solid, .playerClip]

    /// What a player swims in (`MASK_WATER`).
    public static let liquid: ContentFlags = [.water, .lava, .slime]

    /// What can't be seen through (`MASK_OPAQUE`).
    public static let opaque: ContentFlags = [.solid, .slime, .lava]

    /// What stops a shot (`MASK_SHOT`).
    public static let shot: ContentFlags = [.solid, .body, .corpse]
}
