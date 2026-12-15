// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Runs the server commands the client has received since the last ones run (`CG_ExecuteNewServerCommands`,
    /// `cg_servercmds.c`).
    ///
    /// - Parameter latest: The number of the newest command.
    /// - Throws: `EngineError` when a command is lost, or a command's work fails.
    mutating func runServerCommands(upTo latest: Int32) throws(EngineError) {
        while level.serverCommandSequence < latest {
            level.serverCommandSequence += 1
            if try services.serverCommand(level.serverCommandSequence) {
                try runServerCommand()
            }
        }
    }

    /// Runs the server command whose arguments the client has just split (`CG_ServerCommand`, `cg_servercmds.c`).
    ///
    /// A `remapShader` command also falls through to the unknown command's message, as in 1.32b.
    ///
    /// - Throws: `EngineError` when a command's work fails.
    private mutating func runServerCommand() throws(EngineError) {
        let command = argument(0)
        switch command {
        case "":
            return
        case "cp":
            centrePrint(argument(1), y: Self.obituaryLine, characterWidth: Self.bigCharacterSize)
        case "cs":
            try configurationStringChanged()
        case "print":
            print("%s", .string(argument(1)))
        case "chat":
            if variable(.teamChatsOnly).integer == 0 {
                services.startLocalSound(level.media.sounds.talkSound, channel: SoundChannel.localSound.rawValue)
                print("%s\n", .string(Self.chatText(argument(1))))
            }
        case "tchat":
            services.startLocalSound(level.media.sounds.talkSound, channel: SoundChannel.localSound.rawValue)
            let text = Self.chatText(argument(1))
            addToTeamChat(text)
            print("%s\n", .string(text))
        case "vchat", "vtchat", "vtell":
            // `CG_VoiceChat` does nothing without `MISSIONPACK`.
            return
        case "scores":
            parseScores()
        case "tinfo":
            parseTeamInformation()
        case "map_restart":
            try restartMap()
        case "loaddefered":
            try loadDeferredPlayers()
        case "clientLevelShot":
            view.isLevelShot = true
        default:
            if command.matchesIgnoringCase("remapShader"), services.argumentCount == 4 {
                services.remapShader(argument(1), to: argument(2), offset: argument(3))
            }
            print("Unknown client game command: %s\n", .string(command))
        }
    }

    /// Returns a chat line cut to 149 bytes, without the bytes that pad its colon (`CG_RemoveChatEscapeChar`).
    ///
    /// - Parameter text: The line the server sent.
    /// - Returns: The line to print.
    private static func chatText(_ text: String) -> String {
        let bytes = limited(text, to: sayTextCapacity).gameBytes.filter { $0 != 0x19 }
        return String(gameBytes: bytes)
    }

    /// Reads a `scores` command into the scoreboard's rows and the players' scores (`CG_ParseScores`).
    private mutating func parseScores() {
        func number(_ index: Int) -> Int32 { argument(index).bytecodeInteger }
        screen.scoreCount = min(number(1), Int32(Self.clientCount))
        screen.teamScores = [number(2), number(3)]
        screen.scores = [ScoreRow](repeating: ScoreRow(), count: Self.clientCount)
        for row in 0..<max(0, Int(screen.scoreCount)) {
            let base = row * 14
            var score = ScoreRow()
            score.client = number(base + 4)
            score.score = number(base + 5)
            score.ping = number(base + 6)
            score.time = number(base + 7)
            score.scoreFlags = number(base + 8)
            let powerups = number(base + 9)
            score.accuracy = number(base + 10)
            score.impressiveCount = number(base + 11)
            score.excellentCount = number(base + 12)
            score.gauntletCount = number(base + 13)
            score.defendCount = number(base + 14)
            score.assistCount = number(base + 15)
            score.isPerfect = number(base + 16) != 0
            score.captures = number(base + 17)
            if score.client < 0 || score.client >= Int32(Self.clientCount) {
                score.client = 0
            }
            let client = Int(score.client)
            level.clients[client].score = score.score
            level.clients[client].powerups = powerups
            score.team = level.clients[client].team
            screen.scores[row] = score
        }
    }

    /// Reads a `tinfo` command into the team overlay (`CG_ParseTeamInfo`, `cg_servercmds.c`).
    ///
    /// Rows past the overlay's 32, and clients outside 0 to 63, are skipped; id writes past its arrays there.
    private mutating func parseTeamInformation() {
        func number(_ index: Int) -> Int32 { argument(index).bytecodeInteger }
        screen.sortedTeamPlayerCount = number(1)
        for row in 0..<max(0, Int(screen.sortedTeamPlayerCount)) {
            let base = row * 6
            let client = number(base + 2)
            guard row < ClientGameScreen.teamOverlayCapacity, (0..<Int32(Self.clientCount)).contains(client) else {
                continue
            }
            screen.sortedTeamPlayers[row] = client
            level.clients[Int(client)].location = number(base + 3)
            level.clients[Int(client)].health = number(base + 4)
            level.clients[Int(client)].armour = number(base + 5)
            level.clients[Int(client)].currentWeapon = number(base + 6)
            level.clients[Int(client)].powerups = number(base + 7)
        }
    }

    /// Reads the server's rules and the map's name from `CS_SERVERINFO` (`CG_ParseServerinfo`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func parseServerInformation() throws(EngineError) {
        let information = configurationString(0)
        func value(_ key: String) -> String { Self.value(of: key, in: information) }
        level.gameType = value("g_gametype").bytecodeInteger
        try services.setVariable("g_gametype", to: "\(level.gameType)")
        level.deathmatchFlags = value("dmflags").bytecodeInteger
        level.teamFlags = value("teamflags").bytecodeInteger
        level.fragLimit = value("fraglimit").bytecodeInteger
        level.captureLimit = value("capturelimit").bytecodeInteger
        level.timeLimit = value("timelimit").bytecodeInteger
        level.maximumClients = value("sv_maxclients").bytecodeInteger
        level.mapName = formatted(capacity: Self.pathCapacity, "maps/%s.bsp", .string(value("mapname")))
        level.redTeam = Self.limited(value("g_redTeam"), to: Self.teamNameCapacity)
        try services.setVariable("g_redTeam", to: level.redTeam)
        level.blueTeam = Self.limited(value("g_blueTeam"), to: Self.teamNameCapacity)
        try services.setVariable("g_blueTeam", to: level.blueTeam)
    }

    /// Reads the warmup from `CS_WARMUP`, and announces it when it starts (`CG_ParseWarmup`).
    mutating func parseWarmup() {
        let warmup = configurationString(GameConfigurationStrings.warmUp).bytecodeInteger
        screen.warmupCount = -1
        if warmup > 0, screen.warmup <= 0 {
            services.startLocalSound(level.media.sounds.countPrepareSound, channel: SoundChannel.announcer.rawValue)
        }
        screen.warmup = warmup
    }

    /// Reads the scores, the level's start, the flags and the warmup from their configuration strings
    /// (`CG_SetConfigValues`, `cg_servercmds.c`).
    mutating func setConfigurationValues() {
        level.firstScore = configurationString(GameConfigurationStrings.firstScore).bytecodeInteger
        level.secondScore = configurationString(GameConfigurationStrings.secondScore).bytecodeInteger
        level.levelStartTime = configurationString(GameConfigurationStrings.levelStartTime).bytecodeInteger
        if level.gameType == GameType.captureTheFlag.rawValue {
            readFlagStatus(configurationString(GameConfigurationStrings.flagStatus))
        }
        screen.warmup = configurationString(GameConfigurationStrings.warmUp).bytecodeInteger
    }

    /// Reads the two flags' status digits of `CS_FLAGSTATUS`.
    ///
    /// - Parameter text: The string; a missing digit reads as id reads its terminating zero.
    mutating func readFlagStatus(_ text: String) {
        let bytes = text.gameBytes
        let zero = Int32(UInt8(ascii: "0"))
        level.redFlag = (bytes.count > 0 ? Int32(bytes[0]) : 0) - zero
        level.blueFlag = (bytes.count > 1 ? Int32(bytes[1]) : 0) - zero
    }

    /// Draws shaders in place of others as `CS_SHADERSTATE` lists: `old=new:offset@`, repeated
    /// (`CG_ShaderStateChanged`, `cg_servercmds.c`).
    func changeShaderState() {
        var rest = configurationString(GameConfigurationStrings.shaderState).gameBytes[...]
        while !rest.isEmpty {
            guard let equals = rest.firstIndex(of: UInt8(ascii: "=")) else { break }
            let old = String(gameBytes: rest[..<equals])
            let afterEquals = rest[(equals + 1)...]
            guard let colon = afterEquals.firstIndex(of: UInt8(ascii: ":")) else { break }
            let new = String(gameBytes: afterEquals[..<colon])
            let afterColon = afterEquals[(colon + 1)...]
            guard let at = afterColon.firstIndex(of: UInt8(ascii: "@")) else { break }
            let offset = String(gameBytes: afterColon[..<at])
            rest = afterColon[(at + 1)...]
            services.remapShader(old, to: new, offset: offset)
        }
    }

    /// The size of id's buffer for a chat line, terminating zero included (`MAX_SAY_TEXT`, `g_local.h`).
    static let sayTextCapacity = 150

    /// The size of id's buffers for team names, terminating zero included (`MAX_QPATH`).
    static let teamNameCapacity = 64
}
