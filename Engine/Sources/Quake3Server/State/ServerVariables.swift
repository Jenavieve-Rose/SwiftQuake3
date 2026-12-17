// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation
import Quake3Networking

/// The console variables of the server (`SV_Init`, `sv_init.c`).
///
/// They exist from the engine's start, so that a configuration can set them before there is a server.
///
/// ```swift
/// try ServerVariables.register(in: &variables)
/// variables.integer("sv_fps")  // 20
/// ```
public enum ServerVariables {
    /// The most clients a server can have (`MAX_CLIENTS`, `q_shared.h`).
    public static let clientLimit = 64

    /// A variable as the server creates it.
    private typealias Definition = (name: String, value: String, flags: ConsoleVariableFlags)

    /// The variables that anyone may ask a server for.
    private static let publicVariables: [Definition] = [
        ("dmflags", "0", .serverInfo),
        ("fraglimit", "20", .serverInfo),
        ("timelimit", "0", .serverInfo),
        ("g_gametype", "0", [.serverInfo, .latched]),
        ("sv_keywords", "", .serverInfo),
        ("protocol", "\(NetworkProtocol.version68.rawValue)", [.serverInfo, .readOnly]),
        ("mapname", "nomap", [.serverInfo, .readOnly]),
        ("sv_privateClients", "0", .serverInfo),
        ("sv_hostname", "noname", [.serverInfo, .archive]),
        ("sv_maxclients", "8", [.serverInfo, .latched]),
        ("sv_maxRate", "0", [.archive, .serverInfo]),
        ("sv_minPing", "0", [.archive, .serverInfo]),
        ("sv_maxPing", "0", [.archive, .serverInfo]),
        ("sv_floodProtect", "1", [.archive, .serverInfo]),
    ]

    /// The variables that each client takes over from the server.
    private static let sharedVariables: [Definition] = [
        ("sv_cheats", "1", [.systemInfo, .readOnly]),
        ("sv_serverid", "0", [.systemInfo, .readOnly]),
        ("sv_pure", "1", .systemInfo),
        ("sv_paks", "", [.systemInfo, .readOnly]),
        ("sv_pakNames", "", [.systemInfo, .readOnly]),
        ("sv_referencedPaks", "", [.systemInfo, .readOnly]),
        ("sv_referencedPakNames", "", [.systemInfo, .readOnly]),
    ]

    /// The variables that only the server uses.
    private static let privateVariables: [Definition] = [
        ("rconPassword", "", .temporary),
        ("sv_privatePassword", "", .temporary),
        ("sv_fps", "20", .temporary),
        ("sv_timeout", "200", .temporary),
        ("sv_zombietime", "2", .temporary),
        ("nextmap", "", .temporary),
        ("sv_allowDownload", "0", .serverInfo),
        ("sv_master1", "master.quake3arena.com", []),
        ("sv_master2", "", .archive),
        ("sv_master3", "", .archive),
        ("sv_master4", "", .archive),
        ("sv_master5", "", .archive),
        ("sv_reconnectlimit", "3", []),
        ("sv_showloss", "0", []),
        ("sv_padPackets", "0", []),
        ("sv_killserver", "0", []),
        ("sv_mapChecksum", "", .readOnly),
        ("sv_lanForceRate", "1", .archive),
        ("sv_strictAuth", "1", .archive),
    ]

    /// The bots' variables, made so that they are listed and can be set before the bot library starts
    /// (`SV_BotInitCvars`, `sv_bot.c`).
    private static let botVariables: [Definition] = [
        ("bot_enable", "1", []), ("bot_developer", "0", .cheat), ("bot_debug", "0", .cheat),
        ("bot_maxdebugpolys", "2", []), ("bot_groundonly", "1", []), ("bot_reachability", "0", []),
        ("bot_visualizejumppads", "0", .cheat), ("bot_forceclustering", "0", []), ("bot_forcereachability", "0", []),
        ("bot_forcewrite", "0", []), ("bot_aasoptimize", "0", []), ("bot_saveroutingcache", "0", []),
        ("bot_thinktime", "100", .cheat), ("bot_reloadcharacters", "0", []), ("bot_testichat", "0", []),
        ("bot_testrchat", "0", []), ("bot_testsolid", "0", .cheat), ("bot_testclusters", "0", .cheat),
        ("bot_fastchat", "0", []), ("bot_nochat", "0", []), ("bot_pause", "0", .cheat), ("bot_report", "0", .cheat),
        ("bot_grapple", "0", []), ("bot_rocketjump", "1", []), ("bot_challenge", "0", []),
        ("bot_minplayers", "0", []), ("bot_interbreedchar", "", .cheat), ("bot_interbreedbots", "10", .cheat),
        ("bot_interbreedcycle", "20", .cheat), ("bot_interbreedwrite", "", .cheat),
    ]

    /// Creates the variables, in id's order, which is also that of the texts made from them.
    ///
    /// - Parameter variables: The console's variables.
    /// - Throws: `EngineError.fatal` when there is no room for another variable.
    public static func register(in variables: inout ConsoleVariables) throws(EngineError) {
        for definition in publicVariables + sharedVariables + privateVariables + botVariables {
            try variables.register(definition.name, defaultValue: definition.value, flags: definition.flags)
        }
    }

    /// Lets a waiting `sv_maxclients` take effect, within its limits (`SV_BoundMaxClients`).
    ///
    /// - Parameters:
    ///   - minimum: The fewest clients there can be, which is one more than the highest number in use.
    ///   - variables: The console's variables.
    /// - Returns: The number of clients.
    /// - Throws: `EngineError.fatal` when there is no room for another variable.
    static func boundClientCount(
        minimum: Int, in variables: inout ConsoleVariables
    ) throws(EngineError) -> Int {
        let handle = try variables.register("sv_maxclients", defaultValue: "8")
        _ = variables.takeModification(of: handle)
        let wanted = Int(variables.integer("sv_maxclients"))
        if wanted < minimum {
            try variables.set("sv_maxclients", to: "\(minimum)")
        } else if wanted > clientLimit {
            try variables.set("sv_maxclients", to: "\(clientLimit)")
        }
        return Int(variables.integer("sv_maxclients"))
    }
}
