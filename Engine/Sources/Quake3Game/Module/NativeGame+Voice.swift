// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The way a player died to the gauntlet (`MOD_GAUNTLET`, `bg_public.h`).
    static let gauntletDeath: Int32 = 2

    /// The orders `gc` sends, by number (`gc_orders`, `g_cmds.c`).
    static let teamOrders = [
        "hold your position", "hold this position", "come here", "cover me", "guard location",
        "search and destroy", "report",
    ]

    /// Sends a voice chat from a client to everyone `mode` allows, or to one target (`G_Voice`, `g_cmds.c`).
    ///
    /// No one hears voice chats in a tournament. A dedicated server prints each one.
    ///
    /// - Parameters:
    ///   - identifier: The voice chat's name, such as `taunt`.
    ///   - number: The sender's entity.
    ///   - target: The one entity to send it to, or `nil` for everyone the mode allows.
    ///   - mode: Who it is for.
    ///   - isVoiceOnly: Whether the client plays the sound without showing the text.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func voice(
        _ identifier: String, from number: Int, to target: Int?, mode: ChatMode, isVoiceOnly: Bool
    ) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let mode = variable(.gameType).integer < GameType.team.rawValue && mode == .team ? .all : mode
        if let target { return try voiceTo(target, from: number, mode: mode, identifier, isVoiceOnly: isVoiceOnly) }
        if variable(.dedicated).integer != 0 {
            print("voice: %s %s\n", .string(clients[client].persistent.netName), .string(identifier))
        }
        for other in 0..<level.maximumClients {
            try voiceTo(other, from: number, mode: mode, identifier, isVoiceOnly: isVoiceOnly)
        }
    }

    /// Sends a voice chat to one client in use, unless the mode or a tournament keeps it from that client
    /// (`G_VoiceTo`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - other: The receiving entity.
    ///   - number: The sender's entity.
    ///   - mode: Who it is for.
    ///   - identifier: The voice chat's name.
    ///   - isVoiceOnly: Whether the client plays the sound without showing the text.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func voiceTo(
        _ other: Int, from number: Int, mode: ChatMode, _ identifier: String, isVoiceOnly: Bool
    ) throws(EngineError) {
        guard entities[other].isInUse, entities[other].client != nil else { return }
        if mode == .team && !areTeamMates(number, other) { return }
        if variable(.gameType).integer == GameType.tournament.rawValue { return }
        let command = mode == .team ? "vtchat" : mode == .tell ? "vtell" : "vchat"
        let text = QVMFormat.format(
            "%s %d %d %d %s", .string(command), .integer(isVoiceOnly ? 1 : 0),
            .integer(entities[number].state.number), .integer(Int32(mode.colour)), .string(identifier))
        try services.sendServerCommand(text, to: other, in: &self)
    }

    /// Runs `vsay`, `vsay_team`, `vosay` and `vosay_team`: the words after the command as one voice chat
    /// (`Cmd_Voice_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - number: The sender's entity.
    ///   - mode: Who it is for.
    ///   - isVoiceOnly: Whether the client plays the sound without showing the text.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runVoice(_ number: Int, mode: ChatMode, isVoiceOnly: Bool) throws(EngineError) {
        guard services.argumentCount >= 2 else { return }
        try voice(concatenatedArguments(from: 1), from: number, to: nil, mode: mode, isVoiceOnly: isVoiceOnly)
    }

    /// Runs `vtell` and `votell`: a voice chat to one client by number, echoed to the sender unless it is a bot
    /// (`Cmd_VoiceTell_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - number: The sender's entity.
    ///   - isVoiceOnly: Whether the client plays the sound without showing the text.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runVoiceTell(_ number: Int, isVoiceOnly: Bool) throws(EngineError) {
        guard services.argumentCount >= 2, let client = entities[number].client else { return }
        let target = Int(QVMLibrary.integer(from: argument(1, capacity: Self.tokenCapacity)))
        guard target >= 0, target < level.maximumClients, entities[target].isInUse,
            let other = entities[target].client
        else { return }
        let identifier = concatenatedArguments(from: 2)
        try logPrint(
            "vtell: %s to %s: %s\n", .string(clients[client].persistent.netName),
            .string(clients[other].persistent.netName), .string(identifier))
        try voice(identifier, from: number, to: target, mode: .tell, isVoiceOnly: isVoiceOnly)
        if number != target && !entities[number].shared.serverFlags.contains(.bot) {
            try voice(identifier, from: number, to: number, mode: .tell, isVoiceOnly: isVoiceOnly)
        }
    }

    /// Runs `vtaunt`: insults whoever just killed the sender or was just killed by it, praises a team-mate with a
    /// fresh award, or else taunts everyone (`Cmd_VoiceTaunt_f`, `g_cmds.c`).
    ///
    /// Each insult goes to the other player and back to the sender, skipping bots.
    ///
    /// - Parameter number: The sender's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runVoiceTaunt(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if let enemy = entities[number].enemy, let killer = entities[enemy].client,
            clients[killer].lastKilledClient == entities[number].state.number
        {
            try voicePair(number, enemy, "death_insult")
            entities[number].enemy = nil
            return
        }
        let killed = clients[client].lastKilledClient
        if killed >= 0 && killed != entities[number].state.number, let victim = entities[Int(killed)].client {
            let isGauntlet = clients[victim].lastHurtMethod == Self.gauntletDeath
            try voicePair(number, Int(killed), isGauntlet ? "kill_gauntlet" : "kill_insult")
            clients[client].lastKilledClient = -1
            return
        }
        if variable(.gameType).integer >= GameType.team.rawValue {
            for other in 0..<Self.clientLimit {
                guard other != number, let mate = entities[other].client,
                    clients[mate].session.team == clients[client].session.team,
                    clients[mate].rewardTime > level.time
                else { continue }
                return try voicePair(number, other, "praise")
            }
        }
        try voice("taunt", from: number, to: nil, mode: .all, isVoiceOnly: false)
    }

    /// Sends a voice chat to another player and back to the sender, each unless a bot.
    ///
    /// - Parameters:
    ///   - number: The sender's entity.
    ///   - other: The other player's entity.
    ///   - identifier: The voice chat's name.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func voicePair(_ number: Int, _ other: Int, _ identifier: String) throws(EngineError) {
        if !entities[other].shared.serverFlags.contains(.bot) {
            try voice(identifier, from: number, to: other, mode: .tell, isVoiceOnly: false)
        }
        if !entities[number].shared.serverFlags.contains(.bot) {
            try voice(identifier, from: number, to: number, mode: .tell, isVoiceOnly: false)
        }
    }

    /// Runs `gc`: tells a player one of the team orders, and the sender too (`Cmd_GameCommand_f`, `g_cmds.c`).
    ///
    /// id's check lets order 7 through, one past the end of `gc_orders`. The retail bytecode then reads the
    /// pointer after the list, the first of `gameNames`, so the order is "Free For All"; the port says the same.
    ///
    /// - Parameter number: The sender's entity.
    /// - Throws: `EngineError` as ``say(_:from:to:mode:)`` does.
    mutating func runTeamOrder(_ number: Int) throws(EngineError) {
        let player = Int(QVMLibrary.integer(from: argument(1, capacity: Self.tokenCapacity)))
        let order = Int(QVMLibrary.integer(from: argument(2, capacity: Self.tokenCapacity)))
        guard player >= 0, player < Self.clientLimit, order >= 0, order <= Self.teamOrders.count else { return }
        let text = order < Self.teamOrders.count ? Self.teamOrders[order] : Self.gameTypeTitles[0]
        try say(text, from: number, to: player, mode: .tell)
        try say(text, from: number, to: number, mode: .tell)
    }
}
