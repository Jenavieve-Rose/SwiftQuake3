// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (`BFL_*`, `PATROL_*`, `TEAMTP_*`, `CTFS_*`), game/g_local.h (`bot_settings_t`)

/// What a bot did or wants in this AI frame (`BFL_*`, `ai_main.h`).
///
/// ``BotState/flags`` holds them; the attack code sets most each frame and the movement code reads them.
///
/// ```swift
/// bots.states[client].flags.insert(.idealViewSet)
/// ```
struct BotFlags: OptionSet, Sendable, Hashable {
    /// The bits as id's `flags` field holds them.
    let rawValue: Int32

    /// The bot strafes to the right (`BFL_STRAFERIGHT`).
    static let strafeRight = BotFlags(rawValue: 1)

    /// The bot attacked in the last AI frame (`BFL_ATTACKED`).
    static let attacked = BotFlags(rawValue: 2)

    /// The bot jumped while it attacked in the last frame (`BFL_ATTACKJUMPED`).
    static let attackJumped = BotFlags(rawValue: 4)

    /// The bot aimed at its enemy this frame (`BFL_AIMATENEMY`).
    static let aimAtEnemy = BotFlags(rawValue: 8)

    /// The bot goes around obstacles to the right (`BFL_AVOIDRIGHT`).
    static let avoidRight = BotFlags(rawValue: 16)

    /// The bot has set the view angles it wants (`BFL_IDEALVIEWSET`).
    static let idealViewSet = BotFlags(rawValue: 32)

    /// The bot fights without caring whether it dies (`BFL_FIGHTSUICIDAL`).
    static let fightSuicidal = BotFlags(rawValue: 64)
}

/// How a bot walks its patrol points (`PATROL_*`, `ai_main.h`).
///
/// ```swift
/// bots.states[client].team.patrolFlags = [.loop]
/// ```
struct PatrolFlags: OptionSet, Sendable, Hashable {
    /// The bits as id's `patrolflags` field holds them.
    let rawValue: Int32

    /// Start again at the first point after the last (`PATROL_LOOP`).
    static let loop = PatrolFlags(rawValue: 1)

    /// Walk the points back after the last (`PATROL_REVERSE`).
    static let reverse = PatrolFlags(rawValue: 2)

    /// The bot walks the points backwards now (`PATROL_BACK`).
    static let back = PatrolFlags(rawValue: 4)
}

/// What a bot prefers to do for its team (`TEAMTP_*`, `ai_main.h`).
///
/// ```swift
/// if bots.states[client].team.taskPreference.contains(.defender) { goal = .defendKeyArea }
/// ```
struct TeamTaskPreference: OptionSet, Sendable, Hashable {
    /// The bits as id's `teamtaskpreference` field holds them.
    let rawValue: Int32

    /// The bot prefers to defend (`TEAMTP_DEFENDER`).
    static let defender = TeamTaskPreference(rawValue: 1)

    /// The bot prefers to attack (`TEAMTP_ATTACKER`).
    static let attacker = TeamTaskPreference(rawValue: 2)
}

/// How a team leader plays capture the flag (`CTFS_*`, `ai_main.h`).
///
/// ```swift
/// let defenders = bots.states[client].team.ctfStrategy.contains(.aggressive) ? 3 : 5
/// ```
struct CTFStrategy: OptionSet, Sendable, Hashable {
    /// The bits as id's `ctfstrategy` field holds them.
    let rawValue: Int32

    /// Send more players to attack (`CTFS_AGRESSIVE`).
    static let aggressive = CTFStrategy(rawValue: 1)
}

/// What a bot was added with: its character file, skill and team (`bot_settings_t`, `g_local.h`).
///
/// `G_BotConnect` reads them from the bot's user information, and ``BotState/settings`` keeps them.
///
/// ```swift
/// let settings = BotSettings(characterFile: "bots/sarge_c.c", skill: 4, team: "red")
/// ```
struct BotSettings: Sendable, Equatable {
    /// The longest character file name and team name id keeps, with the terminating zero (`MAX_FILEPATH`).
    static let pathCapacity = 144

    /// The character file, such as `bots/sarge_c.c` (`characterfile`).
    var characterFile = ""

    /// The skill, from 1 to 5 (`skill`).
    var skill: Float = 0

    /// The team, such as `red` (`team`).
    var team = ""
}
