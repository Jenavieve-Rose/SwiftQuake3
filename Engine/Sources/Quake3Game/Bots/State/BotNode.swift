// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.h (the `AINode_*` functions a bot state's `ainode` points at), game/ai_main.h
// (`LTG_*`)

/// The node of the deathmatch AI's state machine a bot is in (`bot_state_t.ainode`, `ai_dmnet.c`).
///
/// id keeps a pointer to the node's function; the port keeps which node it is, and ``NativeGame`` runs the node
/// that ``BotState/node`` names each AI frame (14.9d). Each node's `AIEnter_*` function sets it; a cleared bot
/// state has none, which ``BotState/node`` holds as `nil`.
///
/// ```swift
/// bots.states[client].node = .seekLongTermGoal
/// ```
enum BotNode: Sendable, Equatable, CaseIterable {
    /// The level is at its intermission (`AINode_Intermission`).
    case intermission

    /// The bot is a spectator (`AINode_Observer`).
    case observer

    /// The bot is dead and waits to respawn (`AINode_Respawn`).
    case respawn

    /// The bot stands still, as while it chats (`AINode_Stand`).
    case stand

    /// The bot goes to shoot or press something that opens the way (`AINode_Seek_ActivateEntity`).
    case seekActivateEntity

    /// The bot goes for a nearby item (`AINode_Seek_NBG`).
    case seekNearbyGoal

    /// The bot goes for its long-term goal (`AINode_Seek_LTG`).
    case seekLongTermGoal

    /// The bot fights its enemy (`AINode_Battle_Fight`).
    case battleFight

    /// The bot chases an enemy it lost sight of (`AINode_Battle_Chase`).
    case battleChase

    /// The bot retreats from its enemy (`AINode_Battle_Retreat`).
    case battleRetreat

    /// The bot goes for a nearby item while it fights (`AINode_Battle_NBG`).
    case battleNearbyGoal
}

/// The long-term goal a bot has with its team (`LTG_*`, `ai_main.h`).
///
/// ``BotTeamState/longTermGoal`` holds it, `nil` when the bot only roams (id's 0). The raw value is id's number,
/// which a bot's session text keeps across a restart.
///
/// ```swift
/// bots.states[client].team.longTermGoal = .teamHelp
/// bots.states[client].team.goalTime = bots.floatTime + BotTimes.teamHelp
/// ```
enum LongTermGoal: Int32, Sendable, CaseIterable {
    /// Help a team mate (`LTG_TEAMHELP`).
    case teamHelp = 1

    /// Go with a team mate (`LTG_TEAMACCOMPANY`).
    case teamAccompany = 2

    /// Defend a key area (`LTG_DEFENDKEYAREA`).
    case defendKeyArea = 3

    /// Get the enemy's flag (`LTG_GETFLAG`).
    case getFlag = 4

    /// Rush to the team's base (`LTG_RUSHBASE`).
    case rushBase = 5

    /// Return the team's flag (`LTG_RETURNFLAG`).
    case returnFlag = 6

    /// Camp somewhere (`LTG_CAMP`).
    case camp = 7

    /// Camp where the bot was ordered to (`LTG_CAMPORDER`).
    case campOrder = 8

    /// Patrol between points (`LTG_PATROL`).
    case patrol = 9

    /// Get an item (`LTG_GETITEM`).
    case getItem = 10

    /// Kill someone (`LTG_KILL`).
    case kill = 11

    /// Harvest skulls, in Team Arena (`LTG_HARVEST`).
    case harvest = 12

    /// Attack the enemy's base (`LTG_ATTACKENEMYBASE`).
    case attackEnemyBase = 13

    /// Lie under someone, never set by the game (`LTG_MAKELOVE_UNDER`).
    case makeLoveUnder = 14

    /// Lie on top of someone, never set by the game (`LTG_MAKELOVE_ONTOP`).
    case makeLoveOnTop = 15
}

/// How long a bot keeps each team goal, in seconds (`TEAM_*_TIME` and `CTF_*_TIME`, `ai_main.h`).
///
/// ```swift
/// bots.states[client].team.goalTime = bots.floatTime + BotTimes.teamAccompany
/// ```
enum BotTimes {
    /// Helping a team mate: a minute (`TEAM_HELP_TIME`).
    static let teamHelp: Float = 60

    /// Going with a team mate: ten minutes (`TEAM_ACCOMPANY_TIME`).
    static let teamAccompany: Float = 600

    /// Defending a key area: ten minutes (`TEAM_DEFENDKEYAREA_TIME`).
    static let defendKeyArea: Float = 600

    /// Camping: ten minutes (`TEAM_CAMP_TIME`).
    static let camp: Float = 600

    /// Patrolling: ten minutes (`TEAM_PATROL_TIME`).
    static let patrol: Float = 600

    /// Leading a team mate: ten minutes (`TEAM_LEAD_TIME`).
    static let lead: Float = 600

    /// Getting an item: a minute (`TEAM_GETITEM_TIME`).
    static let getItem: Float = 60

    /// Killing someone: three minutes (`TEAM_KILL_SOMEONE`).
    static let killSomeone: Float = 180

    /// Attacking the enemy's base: ten minutes (`TEAM_ATTACKENEMYBASE_TIME`).
    static let attackEnemyBase: Float = 600

    /// Harvesting: two minutes (`TEAM_HARVEST_TIME`).
    static let harvest: Float = 120

    /// Getting the enemy's flag: ten minutes (`CTF_GETFLAG_TIME`).
    static let getFlag: Float = 600

    /// Rushing to the base: two minutes (`CTF_RUSHBASE_TIME`).
    static let rushBase: Float = 120

    /// Returning the flag: three minutes (`CTF_RETURNFLAG_TIME`).
    static let returnFlag: Float = 180

    /// Roaming in capture the flag: a minute (`CTF_ROAM_TIME`).
    static let ctfRoam: Float = 60
}
