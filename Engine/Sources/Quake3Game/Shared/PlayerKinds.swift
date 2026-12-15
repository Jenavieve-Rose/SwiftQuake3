// SPDX-License-Identifier: GPL-2.0-or-later

/// How a player moves (`pmtype_t`, `bg_public.h`).
///
/// A player state keeps it as the number `PlayerState.movementType`, read through `PlayerState.movement`. Movement
/// treats every kind from ``dead`` on as one that can't be steered, so the order matters.
///
/// ```swift
/// if player.movement >= .dead { command.forward = 0 }
/// ```
public enum MovementType: Int32, Comparable, Sendable {
    /// Runs, jumps and turns (`PM_NORMAL`).
    case normal

    /// Flies through walls (`PM_NOCLIP`).
    case noClip

    /// Flies, but walls still stop it (`PM_SPECTATOR`).
    case spectator

    /// Falls freely and can't steer or turn (`PM_DEAD`).
    case dead

    /// Doesn't move at all (`PM_FREEZE`).
    case freeze

    /// Doesn't move, and has no status bar (`PM_INTERMISSION`).
    case intermission

    /// Doesn't move, and has no status bar, at the end of a single-player level (`PM_SPINTERMISSION`).
    case singlePlayerIntermission

    /// Returns `true` if `lhs` comes before `rhs` in id's order of `pmtype_t`; otherwise, `false`.
    ///
    /// The movement code tests `pm_type >= PM_DEAD` to mean dead, frozen or in an intermission.
    ///
    /// - Parameters:
    ///   - lhs: A kind of movement.
    ///   - rhs: Another kind of movement.
    /// - Returns: Whether `lhs` has the smaller raw value.
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What a player's weapon is doing (`weaponstate_t`, `bg_public.h`).
///
/// Movement changes it each frame, and `PlayerState.weaponTime` says how long the state has left. A player state
/// keeps it as the number `PlayerState.weaponState`, read through `PlayerState.weaponStatus`.
///
/// ```swift
/// if player.weaponStatus == .ready { player.weaponTime = 0 }
/// ```
public enum WeaponState: Int32, Sendable {
    /// Ready to fire (`WEAPON_READY`).
    case ready

    /// Coming up after a change (`WEAPON_RAISING`).
    case raising

    /// Going down for a change (`WEAPON_DROPPING`).
    case dropping

    /// Firing (`WEAPON_FIRING`).
    case firing
}

/// The team a player is on (`team_t`, `bg_public.h`).
///
/// A player's team is kept in its persistent statistics, at ``PersistentStatistic/team``.
///
/// ```swift
/// let isWatching = player.persistent[PersistentStatistic.team.rawValue] == Team.spectator.rawValue
/// ```
public enum Team: Int32, Sendable {
    /// No team: every player for themselves (`TEAM_FREE`).
    case free

    /// The red team (`TEAM_RED`).
    case red

    /// The blue team (`TEAM_BLUE`).
    case blue

    /// Watching, not playing (`TEAM_SPECTATOR`).
    case spectator
}

/// A rule set of a match (`gametype_t`, `bg_public.h`).
///
/// The team games come after ``singlePlayer``. *Team Arena*'s three come last; the base game has no rules of its
/// own for them.
///
/// ```swift
/// let isTeamGame = gameType.rawValue >= GameType.team.rawValue
/// ```
public enum GameType: Int32, CaseIterable, Sendable {
    /// Free for all (`GT_FFA`).
    case freeForAll

    /// One against one (`GT_TOURNAMENT`).
    case tournament

    /// Free for all against bots, on the single-player ladder (`GT_SINGLE_PLAYER`).
    case singlePlayer

    /// Team deathmatch (`GT_TEAM`).
    case team

    /// Capture the flag (`GT_CTF`).
    case captureTheFlag

    /// *Team Arena*'s one-flag capture the flag (`GT_1FCTF`).
    case oneFlag

    /// *Team Arena*'s overload, where a team attacks the other's obelisk (`GT_OBELISK`).
    case obelisk

    /// *Team Arena*'s harvester, where players collect skulls (`GT_HARVESTER`).
    case harvester
}
