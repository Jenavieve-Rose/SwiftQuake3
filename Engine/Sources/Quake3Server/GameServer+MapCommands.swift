// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
import Quake3FileSystem
public import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The operator's commands that start, restart and stop levels (`sv_ccmds.c`).
extension GameServer {
    /// Carries out one of the server's console commands, if the line is one (`SV_AddOperatorCommands`,
    /// `sv_ccmds.c`).
    ///
    /// The names are those of id's server, in any case: `heartbeat`, `kick`, `banUser`, `banClient`, `clientkick`,
    /// `status`, `serverinfo`, `systeminfo`, `dumpuser`, `map_restart`, `sectorlist`, `map`, `devmap`, `spmap`,
    /// `spdevmap`, `killserver`, and on a dedicated server `say`. What they print goes to ``takeOutput()``; the
    /// commands they queue, such as the next map, to the console's buffer.
    ///
    /// ```swift
    /// if try !server.execute(CommandArguments(tokenizing: line), frameTime: clock.frameTime) {
    ///     // Not the server's: try the next command system.
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - arguments: The command line.
    ///   - frameTime: The engine's frame time in milliseconds (`com_frameTime`), which a new or restarted level
    ///     takes as its server id.
    /// - Returns: `true` if the line was one of the server's commands; otherwise, `false`.
    /// - Throws: `EngineError` when the game module fails, or a new level can't be loaded.
    public mutating func execute(_ arguments: CommandArguments, frameTime: Int32) throws(EngineError) -> Bool {
        switch arguments[0].lowercasedASCII {
        case "heartbeat": bridge.nextHeartbeatTime = Self.heartbeatNow
        case "kick": try kick(arguments)
        case "banuser": try ban(arguments, byNumber: false)
        case "banclient": try ban(arguments, byNumber: true)
        case "clientkick": try kickByNumber(arguments)
        case "status": printStatus()
        case "serverinfo": printInformation("Server info settings:\n", of: .serverInfo)
        case "systeminfo": printInformation("System info settings:\n", of: .systemInfo)
        case "dumpuser": printUserInformation(arguments)
        case "map_restart": try restartMap(arguments, frameTime: frameTime)
        case "sectorlist": printSectors()
        case "map", "devmap", "spmap", "spdevmap": try startMap(arguments, frameTime: frameTime)
        case "killserver": try shutDown("killserver")
        case "say" where variables.integer("dedicated") != 0: try say(arguments)
        default: return false
        }
        return true
    }

    /// Starts a level on another map, if its file exists (`SV_Map_f`, `sv_ccmds.c`).
    ///
    /// `devmap` and `spdevmap` allow cheats and drop the bots; `spmap` and `spdevmap` also make the game single
    /// player, with no warmup and 8 clients from the next level on. Any other start makes a single-player game
    /// free for all.
    ///
    /// - Parameters:
    ///   - arguments: The command and the map's name.
    ///   - frameTime: The engine's frame time in milliseconds.
    /// - Throws: `EngineError` when the level can't be spawned.
    private mutating func startMap(_ arguments: CommandArguments, frameTime: Int32) throws(EngineError) {
        let map = arguments[1]
        let path = "maps/\(map).bsp"
        guard (try? bridge.files.contents(of: path)) ?? nil != nil else {
            bridge.print("Can't find map \(path)\n")
            return
        }
        try variables.register("g_gametype", defaultValue: "0", flags: [.serverInfo, .userInfo, .latched])
        let command = arguments[0].lowercasedASCII
        let isSinglePlayer = command.hasPrefix("sp")
        let isCheating = command.hasSuffix("devmap")
        if isSinglePlayer {
            try variables.set("g_gametype", to: Float(Self.singlePlayerGameType))
            try variables.set("g_doWarmup", to: 0)
            try variables.set("sv_maxclients", to: "8", by: .player)
        } else if variables.integer("g_gametype") == Self.singlePlayerGameType {
            try variables.set("g_gametype", to: 0)
        }
        try spawn(map, frameTime: frameTime, killingBots: isSinglePlayer || isCheating)
        try variables.set("sv_cheats", to: isCheating ? "1" : "0")
    }

    /// Restarts the level in place, without sending the clients a new game state (`SV_MapRestart_f`,
    /// `sv_ccmds.c`).
    ///
    /// With a delay in seconds (5 when none is given) and `g_doWarmup` off, the restart waits: the time goes in the
    /// warmup configstring and ``runFrame(milliseconds:)`` queues `map_restart 0` when it comes. A change to the
    /// number of clients or the game type spawns the level again instead. Otherwise the game module starts again
    /// from its first memory, runs three frames, connects every client again and runs one more.
    ///
    /// - Parameters:
    ///   - arguments: The command and the delay.
    ///   - frameTime: The engine's frame time in milliseconds, which becomes ``serverID``.
    /// - Throws: `EngineError` when the game module fails.
    private mutating func restartMap(_ arguments: CommandArguments, frameTime: Int32) throws(EngineError) {
        guard frameTime != serverID else { return }
        guard variables.integer("sv_running") != 0 else {
            bridge.print("Server is not running.\n")
            return
        }
        guard bridge.restartTime == 0 else { return }
        let delay = arguments.count > 1 ? arguments[1].integerPrefix : 5
        let bridge = bridge
        if delay != 0, variables.number("g_doWarmup") == 0 {
            bridge.restartTime = time &+ delay &* 1000
            let warmup = "\(bridge.restartTime)"
            try withGame { game throws(EngineError) in
                try bridge.setConfigurationString(warmup, at: ConfigurationStrings.warmup, in: &game)
            }
            return
        }
        if variables["sv_maxclients"]?.isModified == true || variables["g_gametype"]?.isModified == true {
            bridge.print("variable change -- restarting.\n")
            try spawn(variables.string("mapname"), frameTime: frameTime)
            return
        }
        bridge.snapshots.serverBit ^= SnapshotBuilder.serverCountFlag
        serverID = frameTime
        try variables.set("sv_serverid", to: "\(serverID)")
        bridge.state = .loading
        bridge.isRestarting = true
        try restartGame()
        for _ in 0..<Self.settlingFrameCount { try runGameFrame(lasting: Self.settlingFrameTime) }
        bridge.state = .game
        bridge.isRestarting = false
        try withGame { game throws(EngineError) in
            for client in bridge.clients.indices where bridge.clients[client].connection >= .connected {
                try bridge.reenter(client, afterRestartWithDelay: delay, in: &game)
            }
        }
        try runGameFrame(lasting: Self.settlingFrameTime)
    }

    /// Starts the game module again from its first memory, without loading it (`SV_RestartGameProgs`,
    /// `sv_game.c`).
    ///
    /// - Throws: `EngineError` when the module fails.
    private mutating func restartGame() throws(EngineError) {
        guard game != nil else { return }
        try withGame { game throws(EngineError) in try game.shutDown(isRestart: true) }
        let bridge = bridge
        try withGame { game throws(EngineError) in game.restart(print: { bridge.print($0) }) }
        try initialiseGame(isRestart: true)
    }

    /// The `g_gametype` of a single-player game (`GT_SINGLE_PLAYER`, `bg_public.h`).
    static let singlePlayerGameType: Int32 = 2

    /// The ``GameBridge/nextHeartbeatTime`` that makes the next frame send a heartbeat (`SV_Heartbeat_f`).
    static let heartbeatNow: Int32 = -9_999_999
}

extension GameBridge {
    /// Connects a client to the restarted level again and puts it back in the world, or drops it if the game now
    /// refuses it (`SV_MapRestart_f`, `sv_ccmds.c`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - delay: The delay the restart was asked with, for the line printed when the client is refused.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func reenter<Game: GameModule & ~Copyable>(_ client: Int, afterRestartWithDelay delay: Int32, in game: inout Game)
        throws(EngineError)
    {
        let isBot = clients[client].address == .bot
        try sendServerCommand("map_restart\n", to: client, in: &game)
        if let reason = try game.connect(client: client, isFirstTime: false, isBot: isBot) {
            try dropClient(client, reason: reason, in: &game)
            print("SV_MapRestart_f(\(delay)): dropped client \(client) - denied!\n")
            return
        }
        clients[client].connection = .active
        try enterWorld(client, by: clients[client].lastCommand, in: &game)
    }
}
