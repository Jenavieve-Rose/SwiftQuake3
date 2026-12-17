// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (the `bot_*` `vmCvar_t`s and `BotAISetup`'s registrations), game/ai_dmq3.c
// (`bot_grapple` to `g_spSkill`), game/g_bot.c (`bot_minplayers`)

/// The game's copies of the console variables its bot AI reads (`vmCvar_t`, `ai_main.c`, `ai_dmq3.c`, `g_bot.c`).
///
/// ``BotAIState/variables`` holds them. Each starts as id's zeroed `vmCvar_t`, with handle 0, until it is
/// registered: `BotAISetup` registers the first twelve, `BotSetupDeathmatchAI` the deathmatch
/// ones (14.9c), and `G_InitBots` ``minimumPlayers``. The frame brings some up to date with `trap_Cvar_Update`.
///
/// ```swift
/// try services.update(&bots.variables.thinkTime)
/// if bots.variables.thinkTime.integer > 200 { try services.setVariable("bot_thinktime", to: "200") }
/// ```
struct BotVariables: Sendable {
    /// The milliseconds between a bot's AI frames, at most 200 (`bot_thinktime`).
    var thinkTime = GameVariable(handle: 0)

    /// Whether to have the library print its memory use once (`bot_memorydump`).
    var memoryDump = GameVariable(handle: 0)

    /// Whether to have the library save its routing cache once (`bot_saveroutingcache`).
    var saveRoutingCache = GameVariable(handle: 0)

    /// Whether the bots stand still (`bot_pause`).
    var pause = GameVariable(handle: 0)

    /// Whether to put what each bot does in its `CS_BOTINFO` string (`bot_report`).
    var report = GameVariable(handle: 0)

    /// Whether to print whether each player stands in a solid area (`bot_testsolid`).
    var testSolid = GameVariable(handle: 0)

    /// Whether to print the area and cluster each player stands in (`bot_testclusters`).
    var testClusters = GameVariable(handle: 0)

    /// The library's developer mode (`bot_developer`).
    var developer = GameVariable(handle: 0)

    /// The character to interbreed, which starts interbreeding (`bot_interbreedchar`).
    var interbreedCharacter = GameVariable(handle: 0)

    /// The number of bots to interbreed (`bot_interbreedbots`).
    var interbreedBots = GameVariable(handle: 0)

    /// The matches between interbreedings (`bot_interbreedcycle`).
    var interbreedCycle = GameVariable(handle: 0)

    /// The file to write the best bot's goal weights to (`bot_interbreedwrite`).
    var interbreedWrite = GameVariable(handle: 0)

    /// Whether bots use the grappling hook (`bot_grapple`, `ai_dmq3.c`).
    var grapple = GameVariable(handle: 0)

    /// Whether bots rocket jump (`bot_rocketjump`, `ai_dmq3.c`).
    var rocketJump = GameVariable(handle: 0)

    /// Whether bots chat fast (`bot_fastchat`, `ai_dmq3.c`).
    var fastChat = GameVariable(handle: 0)

    /// Whether bots never chat (`bot_nochat`, `ai_dmq3.c`).
    var noChat = GameVariable(handle: 0)

    /// Whether to test the bots' replies (`bot_testrchat`, `ai_dmq3.c`).
    var testReplyChat = GameVariable(handle: 0)

    /// Whether bots turn with the smooth view model (`bot_challenge`, `ai_dmq3.c`).
    var challenge = GameVariable(handle: 0)

    /// Whether bots predict obstacles on their routes (`bot_predictobstacles`, `ai_dmq3.c`).
    var predictObstacles = GameVariable(handle: 0)

    /// The single-player skill (`g_spSkill`, `ai_dmq3.c`).
    var singlePlayerSkill = GameVariable(handle: 0)

    /// The fewest players the server fills up to with bots (`bot_minplayers`, `g_bot.c`).
    var minimumPlayers = GameVariable(handle: 0)
}
