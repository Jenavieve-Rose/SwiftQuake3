// SPDX-License-Identifier: GPL-2.0-or-later

/// An animation of a player model or a carried flag (`animNumber_t`, `bg_public.h`).
///
/// The raw value is what `PlayerState.legsAnimation` and `PlayerState.torsoAnimation` hold, with ``toggleBit``
/// flipped each time an animation starts, so that it starts again even when it is the same one. The order is id's:
/// the numbers go to clients, and a model's `animation.cfg` lists the first ``modelAnimationCount`` in it.
///
/// ```swift
/// let playing = player.legsAnimation & ~Animation.toggleBit == Animation.legsRun.rawValue
/// ```
public enum Animation: Int32, CaseIterable, Sendable {
    /// The first way of dying, legs and torso (`BOTH_DEATH1`).
    case death1

    /// Lying dead after the first way (`BOTH_DEAD1`).
    case dead1

    /// The second way of dying (`BOTH_DEATH2`).
    case death2

    /// Lying dead after the second way (`BOTH_DEAD2`).
    case dead2

    /// The third way of dying (`BOTH_DEATH3`).
    case death3

    /// Lying dead after the third way (`BOTH_DEAD3`).
    case dead3

    /// The torso taunting (`TORSO_GESTURE`).
    case torsoGesture

    /// The torso firing a weapon (`TORSO_ATTACK`).
    case torsoAttack

    /// The torso striking with the gauntlet (`TORSO_ATTACK2`).
    case torsoAttack2

    /// The torso putting a weapon away (`TORSO_DROP`).
    case torsoDrop

    /// The torso bringing a weapon up (`TORSO_RAISE`).
    case torsoRaise

    /// The torso holding a weapon (`TORSO_STAND`).
    case torsoStand

    /// The torso holding the gauntlet (`TORSO_STAND2`).
    case torsoStand2

    /// The legs walking crouched (`LEGS_WALKCR`).
    case legsWalkCrouched

    /// The legs walking (`LEGS_WALK`).
    case legsWalk

    /// The legs running (`LEGS_RUN`).
    case legsRun

    /// The legs running backwards (`LEGS_BACK`).
    case legsBack

    /// The legs swimming (`LEGS_SWIM`).
    case legsSwim

    /// The legs jumping (`LEGS_JUMP`).
    case legsJump

    /// The legs landing (`LEGS_LAND`).
    case legsLand

    /// The legs jumping backwards (`LEGS_JUMPB`).
    case legsJumpBackwards

    /// The legs landing backwards (`LEGS_LANDB`).
    case legsLandBackwards

    /// The legs standing (`LEGS_IDLE`).
    case legsIdle

    /// The legs crouching still (`LEGS_IDLECR`).
    case legsIdleCrouched

    /// The legs turning on the spot (`LEGS_TURN`).
    case legsTurn

    /// *Team Arena*'s torso ordering "get the flag" (`TORSO_GETFLAG`).
    case torsoGetFlag

    /// *Team Arena*'s torso ordering "guard the base" (`TORSO_GUARDBASE`).
    case torsoGuardBase

    /// *Team Arena*'s torso ordering "patrol" (`TORSO_PATROL`).
    case torsoPatrol

    /// *Team Arena*'s torso ordering "follow me" (`TORSO_FOLLOWME`).
    case torsoFollowMe

    /// *Team Arena*'s torso saying yes (`TORSO_AFFIRMATIVE`).
    case torsoAffirmative

    /// *Team Arena*'s torso saying no (`TORSO_NEGATIVE`).
    case torsoNegative

    /// Not an animation: the number of animations a model's file lists, before the ones made from them (`MAX_ANIMATIONS`).
    case modelAnimationCount

    /// The legs walking backwards crouched, made from walking crouched (`LEGS_BACKCR`).
    case legsBackCrouched

    /// The legs walking backwards, made from walking (`LEGS_BACKWALK`).
    case legsBackWalk

    /// A carried flag streaming as the carrier runs (`FLAG_RUN`).
    case flagRun

    /// A carried flag hanging still (`FLAG_STAND`).
    case flagStand

    /// A carried flag going from hanging to streaming (`FLAG_STAND2RUN`).
    case flagStandToRun

    /// The bit flipped each time an animation starts (`ANIM_TOGGLEBIT`).
    public static let toggleBit: Int32 = 128
}
