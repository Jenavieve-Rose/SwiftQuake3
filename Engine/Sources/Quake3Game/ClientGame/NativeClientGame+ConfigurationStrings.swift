// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Rereads the game state after a `cs` command and acts on the string that changed
    /// (`CG_ConfigStringModified`, `cg_servercmds.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when the string's number is out of range, or a player's files are
    ///   malformed.
    mutating func configurationStringChanged() throws(EngineError) {
        let number = argument(1).bytecodeInteger
        level.configurationStrings = services.configurationStrings()
        guard (0..<Int32(Self.configurationStringCount)).contains(number) else {
            throw error("CG_ConfigString: bad index: %i", .integer(number))
        }
        let index = Int(number)
        let text = configurationString(index)
        typealias Strings = GameConfigurationStrings
        switch index {
        case Strings.music:
            startMusic()
        case 0:
            try parseServerInformation()
        case Strings.warmUp:
            parseWarmup()
        case Strings.firstScore:
            level.firstScore = text.bytecodeInteger
        case Strings.secondScore:
            level.secondScore = text.bytecodeInteger
        case Strings.levelStartTime:
            level.levelStartTime = text.bytecodeInteger
        case Strings.voteTime:
            level.voteTime = text.bytecodeInteger
            level.isVoteModified = true
        case Strings.voteYes:
            level.voteYes = text.bytecodeInteger
            level.isVoteModified = true
        case Strings.voteNo:
            level.voteNo = text.bytecodeInteger
            level.isVoteModified = true
        case Strings.voteText:
            level.voteText = Self.limited(text, to: Self.stringCapacity)
        case Strings.teamVoteTime...(Strings.teamVoteTime + 1):
            level.teamVoteTimes[index - Strings.teamVoteTime] = text.bytecodeInteger
            level.isTeamVoteModified[index - Strings.teamVoteTime] = true
        case Strings.teamVoteYes...(Strings.teamVoteYes + 1):
            level.teamVoteYes[index - Strings.teamVoteYes] = text.bytecodeInteger
            level.isTeamVoteModified[index - Strings.teamVoteYes] = true
        case Strings.teamVoteNo...(Strings.teamVoteNo + 1):
            level.teamVoteNo[index - Strings.teamVoteNo] = text.bytecodeInteger
            level.isTeamVoteModified[index - Strings.teamVoteNo] = true
        case Strings.teamVoteText...(Strings.teamVoteText + 1):
            level.teamVoteTexts[index - Strings.teamVoteText] = Self.limited(text, to: Self.stringCapacity)
        case Strings.intermission:
            view.isIntermissionStarted = text.bytecodeInteger != 0
        case Strings.models..<(Strings.models + Strings.modelCount):
            level.gameModels[index - Strings.models] = model(text)
        case Strings.sounds..<(Strings.sounds + Strings.modelCount):
            if text.gameBytes.first != UInt8(ascii: "*") {
                level.gameSounds[index - Strings.sounds] = try sound(text)
            }
        case Strings.players..<(Strings.players + Self.clientCount):
            try newClientInformation(Int32(index - Strings.players))
            buildSpectatorList()
        case Strings.flagStatus:
            if level.gameType == GameType.captureTheFlag.rawValue {
                readFlagStatus(text)
            }
        case Strings.shaderState:
            changeShaderState()
        default:
            break
        }
    }

    /// Adds a team chat line, wrapped at 80 characters at its last space, to the ring of lines the screen
    /// shows (`CG_AddToTeamChat`, `cg_servercmds.c`).
    ///
    /// A wrapped line starts with the colour the line before it ended in.
    ///
    /// - Parameter text: The line, colour codes included.
    mutating func addToTeamChat(_ text: String) {
        let height = min(variable(.teamChatHeight).integer, Int32(ClientGameLevel.teamChatLineCount))
        if height <= 0 || variable(.teamChatTime).integer <= 0 {
            level.teamChatPosition = 0
            level.teamLastChatPosition = 0
            return
        }
        let input = text.gameBytes
        var line: [UInt8] = []
        var length = 0
        var lastColour = UInt8(ascii: "7")
        var lastSpace: Int?
        var index = 0
        func finishLine() {
            let slot = Int(level.teamChatPosition % height)
            level.teamChatLines[slot] = String(gameBytes: line)
            level.teamChatTimes[slot] = view.time
            level.teamChatPosition += 1
        }
        while index < input.count {
            if length > ClientGameLevel.teamChatWidth - 1 {
                if let space = lastSpace {
                    index -= line.count - space
                    index += 1
                    line.removeLast(line.count - space)
                }
                finishLine()
                line = [UInt8(ascii: "^"), lastColour]
                length = 0
                lastSpace = nil
            }
            if Self.isColourCode(input, at: index) {
                line.append(input[index])
                lastColour = input[index + 1]
                line.append(input[index + 1])
                index += 2
                continue
            }
            if input[index] == UInt8(ascii: " ") {
                lastSpace = line.count
            }
            line.append(input[index])
            index += 1
            length += 1
        }
        finishLine()
        if level.teamChatPosition - level.teamLastChatPosition > height {
            level.teamLastChatPosition = level.teamChatPosition - height
        }
    }

    /// Clears the level's effects and restarts its music after a `map_restart` command, announcing the fight
    /// when there is no warmup (`CG_MapRestart`, `cg_servercmds.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func restartMap() throws(EngineError) {
        if variable(.showMisses).integer != 0 {
            print("CG_MapRestart\n")
        }
        clearLocalEntities()
        clearMarks()
        clearParticles()
        view.fragLimitWarnings = 0
        view.timeLimitWarnings = 0
        view.isIntermissionStarted = false
        level.voteTime = 0
        view.isMapRestart = true
        startMusic()
        services.clearLoopingSounds(killingAll: true)
        if screen.warmup == 0 {
            services.startLocalSound(level.media.sounds.countFightSound, channel: SoundChannel.announcer.rawValue)
            centrePrint("FIGHT!", y: 120, characterWidth: Self.giantCharacterWidth * 2)
        }
        try services.setVariable("cg_thirdPerson", to: "0")
    }

    /// Lists the spectators' names, each followed by five spaces, for the scoreboard's scroll
    /// (`CG_BuildSpectatorString`, `cg_main.c`).
    mutating func buildSpectatorList() {
        var list: [UInt8] = []
        for client in level.clients where client.isValid && client.team == Int32(Team.spectator.rawValue) {
            let name = client.name.gameBytes + Array("     ".utf8)
            list += name.prefix(max(0, Self.stringCapacity - 1 - list.count))
        }
        screen.spectatorList = String(gameBytes: list)
        let length = Int32(list.count)
        if length != screen.spectatorLength {
            screen.spectatorLength = length
            screen.spectatorWidth = -1
        }
    }

    /// The number of configuration strings (`MAX_CONFIGSTRINGS`, `q_shared.h`).
    static let configurationStringCount = 1024

    /// The size of id's string buffers, terminating zero included (`MAX_STRING_CHARS`, `q_shared.h`).
    static let stringCapacity = 1024
}
