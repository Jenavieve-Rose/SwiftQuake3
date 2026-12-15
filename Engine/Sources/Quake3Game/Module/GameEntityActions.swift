// SPDX-License-Identifier: GPL-2.0-or-later

/// Where a mover is between its two positions (`moverState_t`, `g_local.h`).
///
/// ``GameEntity/moverState`` holds one; doors, platforms and buttons go from the first position to the second
/// and back.
///
/// ```swift
/// if entity.moverState == .atFirstPosition { entity.moverState = .movingToSecond }
/// ```
public enum MoverState: Int32, Sendable {
    /// At its first position (`MOVER_POS1`).
    case atFirstPosition = 0

    /// At its second position (`MOVER_POS2`).
    case atSecondPosition = 1

    /// On its way from the first position to the second (`MOVER_1TO2`).
    case movingToSecond = 2

    /// On its way from the second position to the first (`MOVER_2TO1`).
    case movingToFirst = 3
}

/// A function an entity runs when its think time comes, where id keeps a pointer in `think`.
///
/// Each case names one of id's functions; ``NativeGame`` runs it. Cases are added as the phases port the
/// functions they name.
///
/// ```swift
/// entity.think = .freeEntity
/// entity.nextThink = level.time + 1000
/// ```
public enum ThinkAction: Sendable, Equatable {
    /// Frees the entity (`G_FreeEntity`).
    case freeEntity

    /// Sinks a dead player's body into the floor, then hides it (`BodySink`, `g_client.c`).
    case sinkBody

    /// Explodes a missile where it is, as when its fuse runs out (`G_ExplodeMissile`, `g_missile.c`).
    case explodeMissile

    /// Lets go of a grappling hook and frees it (`Weapon_HookFree`, `g_weapon.c`).
    case freeHook

    /// Moves a grappling hook with the player it caught and tells its owner where it is (`Weapon_HookThink`,
    /// `g_weapon.c`).
    case followHook

    /// Drops a new item to the floor and makes it touchable (`FinishSpawningItem`, `g_items.c`).
    case finishSpawningItem

    /// Returns a dropped flag to its base after it has lain 30 seconds (`Team_DroppedFlagThink`, `g_team.c`).
    case returnDroppedFlag

    /// Ends a podium player's celebration (`CelebrateStop`, `g_arenas.c`).
    case stopCelebrating

    /// Starts a podium winner's celebration (`CelebrateStart`, `g_arenas.c`).
    case startCelebrating

    /// Keeps the podium and its players in front of the intermission point (`PodiumPlacementThink`,
    /// `g_arenas.c`).
    case placePodium

    /// Brings back an item that was picked up (`RespawnItem`, `g_items.c`).
    case respawnItem

    /// Points a portal surface at its camera (`locateCamera`, `g_misc.c`).
    case locateCamera

    /// Finds what a shooter aims at (`InitShooter_Finish`, `g_misc.c`).
    case finishShooter

    /// Lets a trigger fire again once its wait is over (`multi_wait`, `g_trigger.c`).
    case endWait

    /// Fires a `trigger_always`'s targets and frees it (`trigger_always_think`, `g_trigger.c`).
    case fireAlways

    /// Works out a pusher's velocity from its target (`AimAtTarget`, `g_trigger.c`).
    case aimAtTarget

    /// Fires a timer's targets (`func_timer_think`, `g_trigger.c`).
    case fireTimer

    /// Fires a `target_delay`'s targets (`Think_Target_Delay`, `g_target.c`).
    case fireDelayed

    /// Aims a laser and turns it on or off (`target_laser_start`, `g_target.c`).
    case startLaser

    /// Fires a laser for a frame (`target_laser_think`, `g_target.c`).
    case fireLaser

    /// Numbers the target locations (`target_location_linkup`, `g_target.c`).
    case linkLocations

    /// Sends a mover back to its first position (`ReturnToPos1`, `g_mover.c`).
    case returnToFirstPosition

    /// Puts a mover team in its master's state (`Think_MatchTeam`, `g_mover.c`).
    case matchTeam

    /// Puts a trigger around a door's team (`Think_SpawnNewDoorTrigger`, `g_mover.c`).
    case spawnDoorTrigger

    /// Starts a train moving again after a corner's wait (`Think_BeginMoving`, `g_mover.c`).
    case beginMoving

    /// Chains a train's corners and starts it (`Think_SetupTrainTargets`, `g_mover.c`).
    case setUpTrainTargets
}

/// A function a mover runs when it reaches the end of a move, where id keeps a pointer in `reached`.
///
/// ``NativeGame`` runs it when a part of a mover team on a stopping move gets to its end.
///
/// ```swift
/// entities[number].reached = .binaryMover
/// ```
public enum ReachedAction: Sendable, Equatable {
    /// Stops a door, platform or button at the end it reached (`Reached_BinaryMover`, `g_mover.c`).
    case binaryMover

    /// Sends a train on to its next corner (`Reached_Train`, `g_mover.c`).
    case train
}

/// A function a mover runs when something blocks it, where id keeps a pointer in `blocked`.
///
/// ``NativeGame`` runs the team master's when a part of the team can't push what is in its way.
///
/// ```swift
/// entities[number].blocked = .door
/// ```
public enum BlockedAction: Sendable, Equatable {
    /// Clears the way or turns back (`Blocked_Door`, `g_mover.c`).
    case door
}

/// A function an entity runs when something touches it, where id keeps a pointer in `touch`.
///
/// Cases are added as the phases port the functions they name. A player touches an entity when the two
/// overlap, or, for an item, when the player is close enough to pick it up.
///
/// ```swift
/// entities[number].touch = .item
/// ```
public enum TouchAction: Sendable, Equatable {
    /// Lets a player pick the item up (`Touch_Item`, `g_items.c`).
    case item

    /// Fires a trigger's targets (`Touch_Multi`, `g_trigger.c`).
    case multiple

    /// Throws a player off a jump pad (`trigger_push_touch`, `g_trigger.c`).
    case push

    /// Teleports a player (`trigger_teleporter_touch`, `g_trigger.c`).
    case teleporter

    /// Hurts what touches it (`hurt_touch`, `g_trigger.c`).
    case hurt

    /// Opens a door, or passes a spectator through it (`Touch_DoorTrigger`, `g_mover.c`).
    case doorTrigger

    /// Keeps a raised platform up while a living player stands on it (`Touch_Plat`, `g_mover.c`).
    case platform

    /// Raises a platform at rest (`Touch_PlatCenterTrigger`, `g_mover.c`).
    case platformCentre

    /// Presses a button (`Touch_Button`, `g_mover.c`).
    case button
}

/// A function an entity runs when it is used, where id keeps a pointer in `use`.
///
/// Cases are added as the phases port the functions they name. An entity is used when another one that targets
/// it fires its targets, such as a button pressed or a trigger touched.
///
/// ```swift
/// entities[number].use = .item
/// ```
public enum UseAction: Sendable, Equatable {
    /// Brings the item back (`Use_Item`, `g_items.c`).
    case item

    /// Fires the shooter's missile (`Use_Shooter`, `g_misc.c`).
    case shooter

    /// Fires a trigger's targets (`Use_Multi`, `g_trigger.c`).
    case multiple

    /// Throws the player who used it (`Use_target_push`, `g_trigger.c`).
    case targetPush

    /// Turns a hurting trigger on or off (`hurt_use`, `g_trigger.c`).
    case hurt

    /// Turns a timer on or off (`func_timer_use`, `g_trigger.c`).
    case timer

    /// Gives the targeted items (`Use_Target_Give`, `g_target.c`).
    case give

    /// Takes every powerup (`Use_target_remove_powerups`, `g_target.c`).
    case removePowerups

    /// Fires the targets later (`Use_Target_Delay`, `g_target.c`).
    case delay

    /// Adds to the score (`Use_Target_Score`, `g_target.c`).
    case score

    /// Shows the message (`Use_Target_Print`, `g_target.c`).
    case print

    /// Plays or loops the sound (`Use_Target_Speaker`, `g_target.c`).
    case speaker

    /// Turns the laser on or off (`target_laser_use`, `g_target.c`).
    case laser

    /// Teleports the player who used it (`target_teleporter_use`, `g_target.c`).
    case teleporter

    /// Fires the targets, or one of them (`target_relay_use`, `g_target.c`).
    case relay

    /// Kills the player who used it (`target_kill_use`, `g_target.c`).
    case kill

    /// Moves a door, platform or button (`Use_BinaryMover`, `g_mover.c`).
    case binaryMover
}

/// A function an entity runs when it is hurt, where id keeps a pointer in `pain`.
///
/// Cases are added as the phases port the functions they name; until then no entity has one.
///
/// ```swift
/// let pain: PainAction? = entity.pain
/// ```
public enum PainAction: Sendable, Equatable {}

/// A function an entity runs when it dies, where id keeps a pointer in `die`.
///
/// Cases are added as the phases port the functions they name. Damage runs it when an entity's health runs out:
/// ``player`` lays a player down, and ``body`` gibs a body that is hurt enough.
///
/// ```swift
/// entities[number].die = .player
/// ```
public enum DieAction: Sendable, Equatable {
    /// Kills a player: the obituary, the score and the dropped items (`player_die`, `g_combat.c`).
    case player

    /// Gibs a body left in the body queue (`body_die`, `g_combat.c`).
    case body
}
