// SPDX-License-Identifier: GPL-2.0-or-later

/// What an entity is, which tells clients how to draw it (`entityType_t`, `bg_public.h`).
///
/// The raw value is `EntityState.entityType`. An event with no entity of its own is sent as ``events`` plus the
/// event's number.
///
/// ```swift
/// state.entityType = EntityType.player.rawValue
/// ```
public enum EntityType: Int32, Sendable {
    /// Anything without a kind of its own, drawn from its model (`ET_GENERAL`).
    case general

    /// A player (`ET_PLAYER`).
    case player

    /// An item to pick up (`ET_ITEM`).
    case item

    /// A rocket, grenade or other missile (`ET_MISSILE`).
    case missile

    /// A door, lift or other model that moves (`ET_MOVER`).
    case mover

    /// A beam, such as a laser (`ET_BEAM`).
    case beam

    /// A surface that shows another place (`ET_PORTAL`).
    case portal

    /// A speaker that plays a sound (`ET_SPEAKER`).
    case speaker

    /// A trigger that throws players, which clients predict (`ET_PUSH_TRIGGER`).
    case pushTrigger

    /// A trigger that teleports players, which clients predict (`ET_TELEPORT_TRIGGER`).
    case teleportTrigger

    /// An entity clients are told of but don't draw (`ET_INVISIBLE`).
    case invisible

    /// A grappling hook stuck in a wall (`ET_GRAPPLE`).
    case grapple

    /// A team's own entity (`ET_TEAM`).
    case team

    /// The first of the entities that are only an event: ``events`` plus the event's number (`ET_EVENTS`).
    case events
}

/// How an entity moves over time (`trType_t`, `q_shared.h`).
///
/// The raw value is `Trajectory.kind`, read through `Trajectory.motion`. `Trajectory.place(at:)` and
/// `Trajectory.velocity(at:)` follow it.
///
/// ```swift
/// var path = Trajectory()
/// path.motion = .gravity
/// ```
public enum TrajectoryKind: Int32, Sendable {
    /// Staying at its base (`TR_STATIONARY`).
    case stationary

    /// At its base, which clients move toward between snapshots (`TR_INTERPOLATE`).
    case interpolate

    /// Moving at its delta, in units a second, from its time on (`TR_LINEAR`).
    case linear

    /// Moving at its delta until its time plus its duration, then still (`TR_LINEAR_STOP`).
    case linearStop

    /// Swinging to and fro by its delta, once each duration (`TR_SINE`).
    case sine

    /// Thrown at its delta and falling at the default gravity (`TR_GRAVITY`).
    case gravity
}

/// What sort of item something is (`itemType_t`, `bg_public.h`).
///
/// It is ``GameItem/kind``, and decides what ``GameItem/tag`` means.
///
/// ```swift
/// let weapons = GameItem.all.filter { $0.kind == .weapon }
/// ```
public enum ItemKind: Int32, Sendable {
    /// Not an item: the empty first entry of the list (`IT_BAD`).
    case bad

    /// A weapon; the tag is its ``Weapon`` (`IT_WEAPON`).
    case weapon

    /// Ammunition; the tag is the ``Weapon`` it is for (`IT_AMMO`).
    case ammunition

    /// Armour (`IT_ARMOR`).
    case armour

    /// Health (`IT_HEALTH`).
    case health

    /// A powerup that lasts a while; the tag is its ``Powerup`` (`IT_POWERUP`).
    case powerup

    /// An item kept until it is used; the tag is its ``HoldableItem`` (`IT_HOLDABLE`).
    case holdable

    /// *Team Arena*'s powerup that lasts until death (`IT_PERSISTANT_POWERUP`).
    case persistentPowerup

    /// A team's item, such as a flag; the tag is its ``Powerup`` (`IT_TEAM`).
    case team
}
