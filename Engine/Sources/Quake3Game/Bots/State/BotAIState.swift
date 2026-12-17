// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`botstates`, `numbots`, `floattime`, `regularupdate_time`, `bot_interbreed`,
// `bot_interbreedmatchcount`, `BotAIStartFrame`'s statics), game/ai_dmq3.c (its globals), game/ai_dmnet.c
// (`nodeswitch`), game/ai_cmd.c (`notleader`), game/ai_team.c (`ctftaskpreferences`), game/g_bot.c (its globals)

import Quake3BotLibrary
import Quake3Foundation

/// Everything the game's bot AI keeps between calls, which id keeps in globals and statics (`ai_main.c`,
/// `ai_dmq3.c`, `ai_dmnet.c`, `ai_cmd.c`, `ai_team.c`, `g_bot.c`).
///
/// ``NativeGame/bots`` holds the one value; it is made new with the game, as id's module memory is when the engine
/// loads the module again. Its parts:
///
/// - The bots: ``states``, one for each client slot, and ``botCount``.
/// - The clock: ``floatTime`` is the library's time in seconds, read each frame (`FloatTime()`); the frame's own
///   counters, ``frameTime``, ``libraryResidual`` and ``lastThinkTime``, are `BotAIStartFrame`'s statics.
/// - The console variables in ``variables``, and interbreeding in ``isInterbreeding`` and
///   ``interbreedMatchCount``.
/// - The deathmatch AI's level facts (14.9b–c): game type, flags, alternative routes, teleports, waypoints.
/// - The node machine's log (14.9d), the commands' and team AI's tables (14.9f).
/// - `g_bot.c`'s bot and arena lists, the spawn queue and the minimum-players check.
///
/// ```swift
/// bots.floatTime = try navigationTime()
/// for client in bots.states.indices where bots.states[client].isInUse { try runBotAI(client, thinkTime: 0.1) }
/// ```
struct BotAIState: Sendable {
    /// The longest a bot file, `scripts/bots.txt` or a `.bot` file, may be, in bytes (`MAX_BOTS_TEXT`).
    static let botsTextCapacity = 8192

    /// The longest an arena file may be, in bytes (`MAX_ARENAS_TEXT`).
    static let arenasTextCapacity = 8192

    /// The most bots the lists hold (`MAX_BOTS`).
    static let botCapacity = 1024

    /// The most arenas the lists hold (`MAX_ARENAS`).
    static let arenaCapacity = 1024

    /// The most alternative route goals for each team (`MAX_ALTROUTEGOALS`, `ai_dmq3.c`).
    static let alternativeRouteGoalCapacity = 32

    /// The most node switches the node machine logs in one AI frame (`MAX_NODESWITCHES`, `ai_dmnet.h`).
    static let nodeSwitchCapacity = 50

    /// Each client slot's bot (`botstates`).
    var states = [BotState](repeating: BotState(), count: NativeGame.clientLimit)

    /// The number of bots in use (`numbots`).
    var botCount: Int32 = 0

    /// The library's time in seconds, read at each frame (`floattime`).
    var floatTime: Float = 0

    /// The time of the next update of the level's items (`regularupdate_time`).
    var regularUpdateTime: Float = 0

    /// A Boolean value that indicates whether the bots are interbred at the end of matches (`bot_interbreed`).
    var isInterbreeding = false

    /// The matches since the last interbreeding (`bot_interbreedmatchcount`).
    var interbreedMatchCount: Int32 = 0

    /// The console variables.
    var variables = BotVariables()

    /// The server time of the last frame, in milliseconds (`local_time` in `BotAIStartFrame`).
    var frameTime: Int32 = 0

    /// The milliseconds saved up towards the library's next frame (`botlib_residual`).
    var libraryResidual: Int32 = 0

    /// The think time the bots were last scheduled with (`lastbotthink_time`).
    var lastThinkTime: Int32 = 0

    /// The game type, read when the map loads (`gametype`, `ai_dmq3.c`).
    var gameType: Int32 = 0

    /// The number of client slots, read when the map loads (`maxclients`, `ai_dmq3.c`), which the `maxclients`
    /// statics of `ai_chat.c`, `ai_cmd.c` and `ai_team.c` also cache.
    var maximumClients: Int32 = 0

    /// Where the last teleport took someone (`lastteleport_origin`).
    var lastTeleportOrigin = Vector3.zero

    /// The time of the last teleport (`lastteleport_time`).
    var lastTeleportTime: Float = 0

    /// The highest inline model number of the map (`max_bspmodelindex`).
    var maximumModelIndex: Int32 = 0

    /// The red flag's goal in capture the flag (`ctf_redflag`).
    var redFlag = BotGoal()

    /// The blue flag's goal (`ctf_blueflag`).
    var blueFlag = BotGoal()

    /// A Boolean value that indicates whether the alternative routes are set up (`altroutegoals_setup`).
    var areAlternativeRouteGoalsSetUp = false

    /// The red team's alternative route goals (`red_altroutegoals`, `red_numaltroutegoals`).
    var redAlternativeRouteGoals: [AASAlternativeRouteGoal] = []

    /// The blue team's alternative route goals (`blue_altroutegoals`, `blue_numaltroutegoals`).
    var blueAlternativeRouteGoals: [AASAlternativeRouteGoal] = []

    /// The waypoints taken from id's pool.
    var waypoints = BotWaypointPool()

    /// The node switches logged in this AI frame, each at most 143 bytes (`nodeswitch`, `numnodeswitches`).
    var nodeSwitches: [String] = []

    /// For each client, whether it said it isn't the team leader (`notleader`, `ai_cmd.c`).
    var notLeader = [Bool](repeating: false, count: NativeGame.clientLimit)

    /// For each client, the capture the flag task it prefers (`ctftaskpreferences`, `ai_team.c`).
    var ctfTaskPreferences = [CTFTaskPreference](repeating: CTFTaskPreference(), count: NativeGame.clientLimit)

    /// The bots `scripts/bots.txt` and the `.bot` files describe (`g_botInfos`, `g_numBots`).
    var botInfos: [InfoString] = []

    /// The arenas `scripts/arenas.txt` and the `.arena` files describe (`g_arenaInfos`, `g_numArenas`).
    var arenaInfos: [InfoString] = []

    /// The bots waiting to enter the game (`botSpawnQueue`).
    var spawnQueue = [BotSpawnQueueEntry](repeating: BotSpawnQueueEntry(), count: BotSpawnQueueEntry.depth)

    /// The level time of the last check of `bot_minplayers` (`checkminimumplayers_time`).
    var minimumPlayersCheckTime: Int32 = 0
}

/// A capture the flag task a client prefers, remembered by name (`bot_ctftaskpreference_t`, `ai_team.c`).
///
/// The team AI (14.9f) keeps one for each client in ``BotAIState/ctfTaskPreferences``; the name tells whether the
/// slot still belongs to the same player.
///
/// ```swift
/// bots.ctfTaskPreferences[client] = CTFTaskPreference(name: name, preference: .defender)
/// ```
struct CTFTaskPreference: Sendable, Equatable {
    /// The player's name, at most 35 bytes (`name`).
    var name = ""

    /// The task (`preference`).
    var preference = TeamTaskPreference()
}

/// A bot that enters the game after a delay (`botSpawnQueue_t`, `g_bot.c`).
///
/// `G_AddBot` queues a bot added with a delay, and `G_CheckBotSpawn` begins it once the level time reaches
/// ``spawnTime``; a slot with a ``spawnTime`` of 0 is free.
///
/// ```swift
/// bots.spawnQueue[slot] = BotSpawnQueueEntry(client: client, spawnTime: level.time + delay)
/// ```
struct BotSpawnQueueEntry: Sendable, Equatable {
    /// The number of bots that can wait at once (`BOT_SPAWN_QUEUE_DEPTH`).
    static let depth = 16

    /// The bot's client number (`clientNum`).
    var client = 0

    /// The level time it enters at, in milliseconds, or 0 for a free slot (`spawnTime`).
    var spawnTime: Int32 = 0
}
