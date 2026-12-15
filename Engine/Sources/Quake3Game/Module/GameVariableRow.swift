// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands

/// A console variable the native game module keeps a copy of (the `vmCvar_t` globals of `g_main.c`).
///
/// ``NativeGame`` registers them in ``GameVariableRow/table`` order at `G_InitGame` and brings them up to date
/// each frame; ``NativeGame/variable(_:)`` reads one.
///
/// ```swift
/// if game.variable(.gameType).integer >= GameType.team.rawValue { … }
/// ```
public enum GameSetting: Int, CaseIterable, Sendable {
    /// Whether cheats are allowed; the module only reads what the server set (`sv_cheats`).
    case cheats

    /// Whether the level was restarted by a warm-up rather than loaded (`g_restarted`).
    case restarted

    /// The game type, as a `gametype_t` number (`g_gametype`).
    case gameType

    /// How many client slots the server has (`sv_maxclients`).
    case maximumClients

    /// How many players may play rather than spectate, or 0 for no limit (`g_maxGameClients`).
    case maximumGameClients

    /// Rules as bits, such as no falling damage (`dmflags`).
    case deathmatchFlags

    /// The score that ends the level, or 0 (`fraglimit`).
    case fragLimit

    /// The minutes after which the level ends, or 0 (`timelimit`).
    case timeLimit

    /// The captures that end a capture the flag level, or 0 (`capturelimit`).
    case captureLimit

    /// Whether clients move only when the server runs a frame (`g_synchronousClients`).
    case synchronousClients

    /// Whether team mates hurt each other (`g_friendlyFire`).
    case friendlyFire

    /// Whether new players join the smaller team (`g_teamAutoJoin`).
    case teamAutoJoin

    /// Whether players may join only the smaller team (`g_teamForceBalance`).
    case teamForceBalance

    /// The seconds of warm-up (`g_warmup`).
    case warmUp

    /// Whether levels start with a warm-up (`g_doWarmup`).
    case doWarmUp

    /// The log file's name, or empty for none (`g_log`).
    case log

    /// Whether the log is written at once (`g_logSync`).
    case logSync

    /// The password players need (`g_password`).
    case password

    /// The banned addresses (`g_banIPs`).
    case banIPs

    /// Whether the banned addresses are kept out, rather than the only ones let in (`g_filterBan`).
    case filterBan

    /// Whether players need a password, which the module works out (`g_needpass`).
    case needPassword

    /// Whether the server is dedicated (`dedicated`).
    case dedicated

    /// How fast players run (`g_speed`).
    case speed

    /// The gravity (`g_gravity`).
    case gravity

    /// How far damage pushes (`g_knockback`).
    case knockback

    /// How much quad damage multiplies damage (`g_quadfactor`).
    case quadFactor

    /// The seconds before a weapon comes back (`g_weaponrespawn`).
    case weaponRespawn

    /// The seconds before a weapon comes back in team games (`g_weaponTeamRespawn`).
    case weaponTeamRespawn

    /// The seconds after which dead players respawn, or 0 (`g_forcerespawn`).
    case forceRespawn

    /// The seconds after which idle players are kicked, or 0 (`g_inactivity`).
    case inactivity

    /// Whether to print movement debugging (`g_debugMove`).
    case debugMove

    /// Whether to print damage debugging (`g_debugDamage`).
    case debugDamage

    /// Whether to print each `G_Alloc` (`g_debugAlloc`).
    case debugAllocation

    /// The server's message of the day (`g_motd`).
    case messageOfTheDay

    /// Whether there is blood (`com_blood`).
    case blood

    /// How far the podium is in front of the intermission point (`g_podiumDist`).
    case podiumDistance

    /// How far below it (`g_podiumDrop`).
    case podiumDrop

    /// Whether players may call votes (`g_allowVote`).
    case allowVote

    /// Whether to list the entities once (`g_listEntity`).
    case listEntity

    /// Whether other players' movement is smoothed (`g_smoothClients`).
    case smoothClients

    /// Whether players move in fixed steps (`pmove_fixed`).
    case moveFixed

    /// The length of those steps (`pmove_msec`).
    case moveMilliseconds

    /// Whether global rankings are kept (`g_rankings`).
    case rankings
}

/// One row of the native module's variable table (`cvarTable_t`, `g_main.c`).
///
/// ```swift
/// let row = GameVariableRow.table[0]
/// ```
public struct GameVariableRow: Sendable {
    /// The module's copy it fills, or `nil` for a variable it only creates.
    public let setting: GameSetting?

    /// The variable's name.
    public let name: String

    /// Its value when nothing set it.
    public let defaultValue: String

    /// How the engine treats it.
    public let flags: ConsoleVariableFlags

    /// A Boolean value that indicates whether every client is told when it changes (`trackChange`).
    public let isTracked: Bool

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - setting: The module's copy it fills, or `nil`.
    ///   - name: The variable's name.
    ///   - defaultValue: Its value when nothing set it.
    ///   - flags: How the engine treats it.
    ///   - isTracked: Whether every client is told when it changes.
    init(
        _ setting: GameSetting?, _ name: String, _ defaultValue: String, _ flags: ConsoleVariableFlags,
        isTracked: Bool = false
    ) {
        self.setting = setting
        self.name = name
        self.defaultValue = defaultValue
        self.flags = flags
        self.isTracked = isTracked
    }

    /// The table in registration order, as the retail `baseq3` module has it.
    ///
    /// `gamedate` is the date the retail module was built, so that the native module answers as it does.
    public static let table: [GameVariableRow] = [
        GameVariableRow(.cheats, "sv_cheats", "", []),
        GameVariableRow(nil, "gamename", "baseq3", [.serverInfo, .readOnly]),
        GameVariableRow(nil, "gamedate", "Sep 30 2002", [.readOnly]),
        GameVariableRow(.restarted, "g_restarted", "0", [.readOnly]),
        GameVariableRow(nil, "sv_mapname", "", [.serverInfo, .readOnly]),
        GameVariableRow(.gameType, "g_gametype", "0", [.serverInfo, .userInfo, .latched]),
        GameVariableRow(.maximumClients, "sv_maxclients", "8", [.serverInfo, .latched, .archive]),
        GameVariableRow(.maximumGameClients, "g_maxGameClients", "0", [.serverInfo, .latched, .archive]),
        GameVariableRow(.deathmatchFlags, "dmflags", "0", [.serverInfo, .archive], isTracked: true),
        GameVariableRow(.fragLimit, "fraglimit", "20", [.serverInfo, .archive, .noRestart], isTracked: true),
        GameVariableRow(.timeLimit, "timelimit", "0", [.serverInfo, .archive, .noRestart], isTracked: true),
        GameVariableRow(.captureLimit, "capturelimit", "8", [.serverInfo, .archive, .noRestart], isTracked: true),
        GameVariableRow(.synchronousClients, "g_synchronousClients", "0", [.systemInfo]),
        GameVariableRow(.friendlyFire, "g_friendlyFire", "0", [.archive], isTracked: true),
        GameVariableRow(.teamAutoJoin, "g_teamAutoJoin", "0", [.archive]),
        GameVariableRow(.teamForceBalance, "g_teamForceBalance", "0", [.archive]),
        GameVariableRow(.warmUp, "g_warmup", "20", [.archive], isTracked: true),
        GameVariableRow(.doWarmUp, "g_doWarmup", "0", [], isTracked: true),
        GameVariableRow(.log, "g_log", "games.log", [.archive]),
        GameVariableRow(.logSync, "g_logSync", "0", [.archive]),
        GameVariableRow(.password, "g_password", "", [.userInfo]),
        GameVariableRow(.banIPs, "g_banIPs", "", [.archive]),
        GameVariableRow(.filterBan, "g_filterBan", "1", [.archive]),
        GameVariableRow(.needPassword, "g_needpass", "0", [.serverInfo, .readOnly]),
        GameVariableRow(.dedicated, "dedicated", "0", []),
        GameVariableRow(.speed, "g_speed", "320", [], isTracked: true),
        GameVariableRow(.gravity, "g_gravity", "800", [], isTracked: true),
        GameVariableRow(.knockback, "g_knockback", "1000", [], isTracked: true),
        GameVariableRow(.quadFactor, "g_quadfactor", "3", [], isTracked: true),
        GameVariableRow(.weaponRespawn, "g_weaponrespawn", "5", [], isTracked: true),
        GameVariableRow(.weaponTeamRespawn, "g_weaponTeamRespawn", "30", [], isTracked: true),
        GameVariableRow(.forceRespawn, "g_forcerespawn", "20", [], isTracked: true),
        GameVariableRow(.inactivity, "g_inactivity", "0", [], isTracked: true),
        GameVariableRow(.debugMove, "g_debugMove", "0", []),
        GameVariableRow(.debugDamage, "g_debugDamage", "0", []),
        GameVariableRow(.debugAllocation, "g_debugAlloc", "0", []),
        GameVariableRow(.messageOfTheDay, "g_motd", "", []),
        GameVariableRow(.blood, "com_blood", "1", []),
        GameVariableRow(.podiumDistance, "g_podiumDist", "80", []),
        GameVariableRow(.podiumDrop, "g_podiumDrop", "70", []),
        GameVariableRow(.allowVote, "g_allowVote", "1", [.archive]),
        GameVariableRow(.listEntity, "g_listEntity", "0", []),
        GameVariableRow(.smoothClients, "g_smoothClients", "1", []),
        GameVariableRow(.moveFixed, "pmove_fixed", "0", [.systemInfo]),
        GameVariableRow(.moveMilliseconds, "pmove_msec", "8", [.systemInfo]),
        GameVariableRow(.rankings, "g_rankings", "0", []),
    ]
}
