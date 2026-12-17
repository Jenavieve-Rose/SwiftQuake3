// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotMatchMessage`, `BotGetTime`, `BotAddressedToBot`, `FindClientByName`,
// `FindEnemyByName`, `NumPlayersOnSameTeam`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Acts on a chat or order sent to a bot, and returns whether it was one the bot understands
    /// (`BotMatchMessage`, `ai_cmd.c`).
    ///
    /// The message is looked up in the match templates of the miscellaneous, initial team chat and capture the flag
    /// contexts, and the template's kind picks the handler. A kind the bot knows nothing about is printed as id
    /// prints it, and still counts as understood.
    ///
    /// ```swift
    /// if try matchBotMessage(client, message: text) { try removeBotConsoleMessage(chatState, handle: handle) }
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - message: The message, without colours.
    /// - Returns: `true` if the message matched a command; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchBotMessage(_ client: Int, message: String) throws(EngineError) -> Bool {
        guard let match = try findBotMatch(message, contexts: TeamMessage.Context.orders.rawValue) else { return false }
        switch TeamMessage.Kind(rawValue: match.type) {
        case .help, .accompany: try matchHelpAccompany(client, match)
        case .defendKeyArea: try matchDefendKeyArea(client, match)
        case .camp: try matchCamp(client, match)
        case .patrol: try matchPatrol(client, match)
        case .getFlag: try matchGetFlag(client, match)
        case .rushBase: try matchRushBase(client, match)
        case .returnFlag: try matchReturnFlag(client, match)
        case .taskPreference: try matchTaskPreference(client, match)
        case .captureTheFlag: try matchCaptureTheFlag(client, match)
        case .getItem: try matchGetItem(client, match)
        case .joinSubteam: try matchJoinSubteam(client, match)
        case .leaveSubteam: try matchLeaveSubteam(client, match)
        case .whichTeam: try matchWhichTeam(client, match)
        case .checkpoint: try matchCheckpoint(client, match)
        case .createNewFormation, .formationPosition:
            try botSayTeam(client, "the part of my brain to create formations has been damaged")
        case .formationSpace: try matchFormationSpace(client, match)
        case .doFormation, .wait: break
        case .dismiss: try matchDismiss(client, match)
        case .startTeamLeadership: try matchStartTeamLeadership(client, match)
        case .stopTeamLeadership: try matchStopTeamLeadership(client, match)
        case .whoIsTeamLeader: try matchWhoIsTeamLeader(client)
        case .whatAreYouDoing: try matchWhatAreYouDoing(client, match)
        case .whatIsMyCommand: try matchWhatIsMyCommand(client)
        case .whereAreYou: try matchWhereAreYou(client, match)
        case .leadTheWay: try matchLeadTheWay(client, match)
        case .kill: try matchKill(client, match)
        case .enterGame: try matchEnterGame(match)
        case .newLeader: try matchNewLeader(client, match)
        case .suicide: try matchSuicide(client, match)
        default: try botPrint(.message, "unknown match type\n")
        }
        return true
    }

    /// Returns the text of one of a match's variables, cut to a buffer (`trap_BotMatchVariable`).
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - variable: The variable's slot, one of ``TeamMessage/Variable``.
    ///   - capacity: The size of id's buffer, with its zero byte; a chat's size unless id's code says otherwise.
    /// - Returns: The text, empty for a variable the match hasn't.
    /// - Throws: `EngineError` when the library call fails.
    mutating func matchedText(_ match: BotMessageMatch, _ variable: Int, capacity: Int = TeamMessage.capacity)
        throws(EngineError) -> String
    {
        try botMatchVariable(match, variable, capacity: capacity)
    }

    /// Says the chat a bot has ready to one player, the team or everyone (`trap_BotEnterChat`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The player to tell, for ``BotChatDestination/tell``; ignored otherwise.
    ///   - destination: Whom to say it to.
    /// - Throws: `EngineError` when the library call fails.
    mutating func sayChat(_ client: Int, to target: Int, _ destination: BotChatDestination) throws(EngineError) {
        try enterBotChat(bots.states[client].chatState, client: target, to: destination)
    }

    /// Returns the end of the time a chat gave, or 0 when it gave none (`BotGetTime`, `ai_cmd.c`).
    ///
    /// A time is a number of minutes or seconds, "for ever" (99,999,999 seconds), "for a while" (ten minutes) or
    /// "for a long time" (half an hour).
    ///
    /// - Parameter match: The matched order.
    /// - Returns: The time the order ends, in seconds of ``BotAIState/floatTime``, or 0.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchedTime(_ match: BotMessageMatch) throws(EngineError) -> Float {
        guard TeamMessage.Subtype(rawValue: match.subtype).contains(.time) else { return 0 }
        let text = try matchedText(match, TeamMessage.Variable.time)
        guard let time = try findBotMatch(text, contexts: TeamMessage.Context.time.rawValue) else { return 0 }
        let number = try matchedText(time, TeamMessage.Variable.time)
        let seconds = Self.orderDuration(time.type, number: number)
        return seconds > 0 ? bots.floatTime + seconds : 0
    }

    /// Returns the seconds a matched length of time stands for, or 0 for none (the inside of `BotGetTime`).
    ///
    /// ```swift
    /// NativeGame.orderDuration(TeamMessage.Kind.minutes.rawValue, number: "2")  // 120
    /// ```
    ///
    /// - Parameters:
    ///   - kind: The time match's kind, a ``TeamMessage/Kind`` raw value.
    ///   - number: The match's number, read with `atof` for minutes and seconds.
    /// - Returns: The length in seconds: 99,999,999 for ever, 600 for a while, 1,800 for a long time.
    static func orderDuration(_ kind: Int32, number: String) -> Float {
        switch TeamMessage.Kind(rawValue: kind) {
        case .forever: Float(99_999_999.0)
        case .forAWhile: 10 * 60
        case .forALongTime: 30 * 60
        case .minutes: QVMLibrary.float(from: number) * 60
        case .seconds: QVMLibrary.float(from: number)
        default: 0
        }
    }

    /// Returns `true` if an order is meant for a bot (`BotAddressedToBot`, `ai_cmd.c`); otherwise, `false`.
    ///
    /// Only a team mate's orders count. An order that names whom it is for counts when one of the names is in the
    /// bot's name or its sub-team's, or when it is for everyone. An order to no one in particular that wasn't told
    /// to the bot alone counts with a chance of one in the number of the bot's other team mates, so that not
    /// every bot obeys it.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Returns: Whether the bot should act on the order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func isAddressed(to client: Int, _ match: BotMessageMatch) throws(EngineError) -> Bool {
        let speaker = try matchedText(match, TeamMessage.Variable.netName)
        guard try teammate(named: speaker, of: client) >= 0 else { return false }
        guard TeamMessage.Subtype(rawValue: match.subtype).contains(.addressed) else {
            let tell = try findBotMatch(match.text, contexts: TeamMessage.Context.replyChat.rawValue)
            if tell?.type != TeamMessage.Kind.chatTell.rawValue {
                // Make sure not everyone reacts to the message.
                let share = 1 / Float(try playersOnSameTeam(client) - 1)
                if random.fraction() > share { return false }
            }
            return true
        }
        var addressee = try matchedText(match, TeamMessage.Variable.addressee)
        let botName = try clientName(client, capacity: 128)
        while let found = try findBotMatch(addressee, contexts: TeamMessage.Context.addressee.rawValue) {
            if found.type == TeamMessage.Kind.everyone.rawValue { return true }
            let name = try matchedText(found, TeamMessage.Variable.teammate)
            if !name.isEmpty {
                if try Self.offsetIgnoringCase(of: name, in: botName) != nil { return true }
                if try Self.offsetIgnoringCase(of: name, in: bots.states[client].team.subteam) != nil { return true }
            }
            guard found.type == TeamMessage.Kind.multipleNames.rawValue else { break }
            addressee = try matchedText(found, TeamMessage.Variable.more)
        }
        return false
    }

    /// The number of client slots id's searches by name look at: `sv_maxclients`, at most 64.
    var namedClientSlots: Int {
        max(0, min(Int(services.variableInteger("sv_maxclients")), Self.clientLimit))
    }

    /// Returns the first client whose name is a name, ignoring case, or else contains it
    /// (`FindClientByName`, `ai_cmd.c`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The client number, or -1 for none.
    /// - Throws: `EngineError` when a name can't be read.
    func findClient(named name: String) throws(EngineError) -> Int {
        try findClient(named: name) { _ throws(EngineError) in true }
    }

    /// Returns the first client not on a bot's team whose name is a name, ignoring case, or else contains it
    /// (`FindEnemyByName`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - client: The bot's client number.
    /// - Returns: The client number, or -1 for none.
    /// - Throws: `EngineError` when a name can't be read.
    func findEnemy(named name: String, of client: Int) throws(EngineError) -> Int {
        try findClient(named: name) { other throws(EngineError) in try !isSameTeam(client, entity: other) }
    }

    /// Returns the first client that passes a test whose name is a name, ignoring case, or else contains it.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - isCandidate: Called with each client number in order; returns whether the client may be the one.
    /// - Returns: The client number, or -1 for none.
    /// - Throws: `EngineError` when a name can't be read.
    private func findClient(named name: String, where isCandidate: (Int) throws(EngineError) -> Bool)
        throws(EngineError) -> Int
    {
        let slots = namedClientSlots
        for other in 0..<slots where try isCandidate(other) {
            if try clientName(other, capacity: InfoString.Size.standard.limit).matchesIgnoringCase(name) {
                return other
            }
        }
        for other in 0..<slots where try isCandidate(other) {
            let otherName = try clientName(other, capacity: InfoString.Size.standard.limit)
            if try Self.offsetIgnoringCase(of: name, in: otherName) != nil { return other }
        }
        return -1
    }

    /// Returns the number of players with a configuration string whose next client is on a bot's team
    /// (`NumPlayersOnSameTeam`, `ai_cmd.c`).
    ///
    /// id tests client `i + 1` for the configuration string of client `i`, and the port keeps that.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The count.
    /// - Throws: `EngineError` when a configuration string can't be read.
    func playersOnSameTeam(_ client: Int) throws(EngineError) -> Int32 {
        var count: Int32 = 0
        for other in 0..<namedClientSlots
        where try !services.configurationString(at: GameConfigurationStrings.players + other).isEmpty {
            if try isSameTeam(client, entity: other + 1) { count += 1 }
        }
        return count
    }
}
