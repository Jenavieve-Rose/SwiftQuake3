// SPDX-License-Identifier: GPL-2.0-or-later

/// A slot of a player's statistics (`statIndex_t`, `bg_public.h`).
///
/// The raw value is the index into `PlayerState.statistics`, which the subscript `PlayerState[_:]` reads. The
/// base game's order; *Team Arena* puts a persistent powerup after ``holdableItem``.
///
/// ```swift
/// player[.health] = player[.maximumHealth]
/// ```
public enum PlayerStatistic: Int, Sendable {
    /// The player's health; at 0 or less the player is dead (`STAT_HEALTH`).
    case health

    /// The index in ``GameItem/all`` of the item held, or 0 for none (`STAT_HOLDABLE_ITEM`).
    case holdableItem

    /// A bit for each ``Weapon`` the player has, by its raw value (`STAT_WEAPONS`).
    case weapons

    /// The player's armour (`STAT_ARMOR`).
    case armour

    /// The direction a dead player looks, in degrees (`STAT_DEAD_YAW`).
    case deadYaw

    /// A bit for each client that wants the intermission to end (`STAT_CLIENTS_READY`).
    case clientsReady

    /// The most health the player can have, which the handicap lowers (`STAT_MAX_HEALTH`).
    case maximumHealth
}

/// A slot of the statistics that a respawn keeps (`persEnum_t`, `bg_public.h`).
///
/// The raw value is the index into `PlayerState.persistent`. The server reads ``score`` itself, so its place must
/// not change.
///
/// ```swift
/// let team = player.persistent[PersistentStatistic.team.rawValue]
/// ```
public enum PersistentStatistic: Int, Sendable {
    /// The player's score (`PERS_SCORE`).
    case score

    /// The damage the player has dealt, so a hit can be heard when it changes (`PERS_HITS`).
    case hits

    /// The player's rank, or the team's (`PERS_RANK`).
    case rank

    /// The raw value of the player's ``Team`` (`PERS_TEAM`).
    case team

    /// How many times the player has appeared (`PERS_SPAWN_COUNT`).
    case spawnCount

    /// Bits that are flipped for events (`PERS_PLAYEREVENTS`).
    case playerEvents

    /// The client number of whoever last hurt the player (`PERS_ATTACKER`).
    case attacker

    /// The health and armour of the player last hurt (`PERS_ATTACKEE_ARMOR`).
    case attackeeArmour

    /// How many times the player has been killed (`PERS_KILLED`).
    case killed

    /// How many "impressive" awards, for two railgun hits in a row (`PERS_IMPRESSIVE_COUNT`).
    case impressiveCount

    /// How many "excellent" awards, for two kills close together (`PERS_EXCELLENT_COUNT`).
    case excellentCount

    /// How many "defend" awards (`PERS_DEFEND_COUNT`).
    case defendCount

    /// How many "assist" awards (`PERS_ASSIST_COUNT`).
    case assistCount

    /// How many kills with the gauntlet (`PERS_GAUNTLET_FRAG_COUNT`).
    case gauntletFragCount

    /// How many flags the player has captured (`PERS_CAPTURES`).
    case captures
}

/// A weapon (`weapon_t`, `bg_public.h`).
///
/// The raw value is a player's `PlayerState.weapon` and the index of its ammunition in `PlayerState.ammunition`.
/// *Team Arena*'s three weapons come after ``grapplingHook`` and aren't in the base game.
///
/// ```swift
/// player[.weapons] |= 1 << Weapon.railgun.rawValue
/// ```
public enum Weapon: Int32, CaseIterable, Sendable {
    /// No weapon (`WP_NONE`).
    case none

    /// The gauntlet (`WP_GAUNTLET`).
    case gauntlet

    /// The machine gun (`WP_MACHINEGUN`).
    case machineGun

    /// The shotgun (`WP_SHOTGUN`).
    case shotgun

    /// The grenade launcher (`WP_GRENADE_LAUNCHER`).
    case grenadeLauncher

    /// The rocket launcher (`WP_ROCKET_LAUNCHER`).
    case rocketLauncher

    /// The lightning gun (`WP_LIGHTNING`).
    case lightningGun

    /// The railgun (`WP_RAILGUN`).
    case railgun

    /// The plasma gun (`WP_PLASMAGUN`).
    case plasmaGun

    /// The BFG10K (`WP_BFG`).
    case bfg

    /// The grappling hook (`WP_GRAPPLING_HOOK`).
    case grapplingHook

    /// The number of weapons in the base game, one more than the last (`WP_NUM_WEAPONS`).
    public static let count: Int32 = 11
}

/// A powerup (`powerup_t`, `bg_public.h`).
///
/// The raw value is the index into `PlayerState.powerups`, which holds the server time the powerup ends, or 0.
/// The flags count as powerups so that a carrier can be shown. The last five are *Team Arena*'s.
///
/// ```swift
/// let flies = player.powerups[Powerup.flight.rawValue] != 0
/// ```
public enum Powerup: Int, CaseIterable, Sendable {
    /// No powerup (`PW_NONE`).
    case none

    /// Quad damage (`PW_QUAD`).
    case quad

    /// The battle suit (`PW_BATTLESUIT`).
    case battleSuit

    /// Haste (`PW_HASTE`).
    case haste

    /// Invisibility (`PW_INVIS`).
    case invisibility

    /// Regeneration (`PW_REGEN`).
    case regeneration

    /// Flight (`PW_FLIGHT`).
    case flight

    /// The red flag, carried (`PW_REDFLAG`).
    case redFlag

    /// The blue flag, carried (`PW_BLUEFLAG`).
    case blueFlag

    /// The neutral flag of one-flag capture the flag, carried (`PW_NEUTRALFLAG`).
    case neutralFlag

    /// *Team Arena*'s scout (`PW_SCOUT`).
    case scout

    /// *Team Arena*'s guard (`PW_GUARD`).
    case guardian

    /// *Team Arena*'s doubler (`PW_DOUBLER`).
    case doubler

    /// *Team Arena*'s ammunition regeneration (`PW_AMMOREGEN`).
    case ammunitionRegeneration

    /// Invulnerability (`PW_INVULNERABILITY`).
    case invulnerability
}

/// An item a player holds until using it (`holdable_t`, `bg_public.h`).
///
/// It is an item's ``GameItem/tag`` when its kind is ``ItemKind/holdable``. The last three are *Team Arena*'s.
///
/// ```swift
/// let medkit = GameItem.index(holding: .medkit)
/// ```
public enum HoldableItem: Int32, Sendable {
    /// Nothing (`HI_NONE`).
    case none

    /// The personal teleporter (`HI_TELEPORTER`).
    case teleporter

    /// The medkit (`HI_MEDKIT`).
    case medkit

    /// *Team Arena*'s kamikaze (`HI_KAMIKAZE`).
    case kamikaze

    /// *Team Arena*'s portal (`HI_PORTAL`).
    case portal

    /// *Team Arena*'s invulnerability (`HI_INVULNERABILITY`).
    case invulnerability
}
