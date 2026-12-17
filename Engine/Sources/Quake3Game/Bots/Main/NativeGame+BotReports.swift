// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotAI_Print`, `BotTestAAS`, `BotReportStatus`, `BotTeamplayReport`,
// `BotSetInfoConfigString`, `BotUpdateInfoConfigStrings`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The size of the buffers for names and actions in `ai_main.c`, with the zero byte (`MAX_MESSAGE_SIZE`).
    static let botMessageCapacity = 256

    /// Prints a bot AI message with the prefix of its kind, or ends the game for ``BotPrintKind/exit``
    /// (`BotAI_Print`).
    ///
    /// ```swift
    /// try botPrint(.fatal, "BotAI: client %d is not setup\n", .integer(Int32(client)))
    /// ```
    ///
    /// - Parameters:
    ///   - kind: The kind of message.
    ///   - format: The message, with `vsprintf`'s specifiers.
    ///   - arguments: The values for the specifiers.
    /// - Throws: `EngineError.drop` for ``BotPrintKind/exit``, as id's `G_Error`.
    func botPrint(_ kind: BotPrintKind, _ format: String, _ arguments: QVMArgument...) throws(EngineError) {
        let text = QVMFormat.format(format, arguments: arguments)
        switch kind {
        case .message: print("%s", .string(text))
        case .warning: print("^3Warning: %s", .string(text))
        case .error: print("^1Error: %s", .string(text))
        case .fatal: print("^1Fatal: %s", .string(text))
        case .exit: throw .drop(QVMFormat.format("^1Exit: %s", .string(text)))
        }
    }

    /// Prints whether a player stands in a solid area or which area and cluster, for `bot_testsolid` and
    /// `bot_testclusters` (`BotTestAAS`).
    ///
    /// `ClientThink` calls it for every player each command; it brings both variables up to date first, even
    /// before `BotAISetup` registered them, as id does.
    ///
    /// - Parameter origin: The player's origin.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func testBotNavigation(at origin: Vector3) throws(EngineError) {
        try services.update(&bots.variables.testSolid)
        try services.update(&bots.variables.testClusters)
        if bots.variables.testSolid.integer != 0 {
            guard try isNavigationInitialized() else { return }
            let area = try botPointArea(origin)
            try botPrint(.message, area != 0 ? "\remtpy area" : "\r^1SOLID area")
        } else if bots.variables.testClusters.integer != 0 {
            guard try isNavigationInitialized() else { return }
            let area = try botPointArea(origin)
            if area == 0 {
                try botPrint(.message, "\r^1Solid!                              ")
            } else {
                let information = try areaInformation(area)
                try botPrint(
                    .message, "\rarea %d, cluster %d       ", .integer(area), .integer(information?.cluster ?? 0))
            }
        }
    }

    /// Prints one bot's line of a team report: its name, whether it leads, its flag and what it does
    /// (`BotReportStatus`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a later chunk's call or the library fails.
    mutating func reportBotStatus(_ client: Int) throws(EngineError) {
        let name = try clientName(client, capacity: Self.botMessageCapacity)
        let leader = name.matchesIgnoringCase(bots.states[client].team.leader) ? "L" : " "
        var flag = "  "
        if bots.gameType == GameType.captureTheFlag.rawValue, try isCarryingCTFFlag(client) {
            flag = try botTeam(client) == .red ? "^1F " : "^4F "
        }
        let action = try botAction(client, isReport: true)
        try botPrint(.message, "%-20s%s%s: %s\n", .string(name), .string(leader), .string(flag), .string(action))
    }

    /// Prints what each bot of the red team, then of the blue team, does (`BotTeamplayReport`).
    ///
    /// - Throws: `EngineError` when a later chunk's call or the library fails.
    mutating func reportTeamplay() throws(EngineError) {
        for (heading, team) in [("^1RED\n", Team.red), ("^4BLUE\n", Team.blue)] {
            try botPrint(.message, heading)
            for client in try namedBots() {
                let information = try services.configurationString(at: GameConfigurationStrings.players + client)
                if QVMLibrary.integer(from: Self.value(of: "t", in: information)) == team.rawValue {
                    try reportBotStatus(client)
                }
            }
        }
    }

    /// Sets a bot's `CS_BOTINFO` string: whether it leads, what it carries and what it does
    /// (`BotSetInfoConfigString`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a later chunk's call or the library fails.
    mutating func setBotInformationString(_ client: Int) throws(EngineError) {
        let name = try clientName(client, capacity: Self.botMessageCapacity)
        let leader = name.matchesIgnoringCase(bots.states[client].team.leader) ? "L" : " "
        var carrying = "  "
        if bots.gameType == GameType.captureTheFlag.rawValue, try isCarryingCTFFlag(client) { carrying = "F " }
        let action = try botAction(client, isReport: false)
        let text = QVMFormat.format(
            "l\\%s\\c\\%s\\a\\%s", .string(leader), .string(carrying), .string(action))
        try services.setConfigurationString(text, at: GameConfigurationStrings.botInformation + client, in: &self)
    }

    /// Sets the `CS_BOTINFO` string of every bot that has a name, for `bot_report` (`BotUpdateInfoConfigStrings`).
    ///
    /// - Throws: `EngineError` when a later chunk's call or the library fails.
    mutating func updateBotInformationStrings() throws(EngineError) {
        for client in try namedBots() { try setBotInformationString(client) }
    }

    /// Returns the bots below `maxclients` whose player configuration string has a name, in client order.
    ///
    /// - Returns: The client numbers.
    /// - Throws: `EngineError` when the engine fails.
    private func namedBots() throws(EngineError) -> [Int] {
        var found: [Int] = []
        let limit = min(Int(bots.maximumClients), bots.states.count)
        for client in 0..<max(limit, 0) where bots.states[client].isAllocated && bots.states[client].isInUse {
            let information = try services.configurationString(at: GameConfigurationStrings.players + client)
            if information.isEmpty || Self.value(of: "n", in: information).isEmpty { continue }
            found.append(client)
        }
        return found
    }

    /// Returns what a bot does by its long-term goal, as the report or the information string words it.
    ///
    /// The two differ for a bot without a team goal: the report says `roaming`, the information string names the
    /// goal on top of the bot's stack. The information string cuts the words to `Com_sprintf`'s buffer.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - isReport: Whether the words are for `BotReportStatus` rather than `BotSetInfoConfigString`.
    /// - Returns: The action, such as `helping Sarge`.
    /// - Throws: `EngineError` when a later chunk's call or the library fails.
    private mutating func botAction(_ client: Int, isReport: Bool) throws(EngineError) -> String {
        let team = bots.states[client].team
        let capacity = Self.botMessageCapacity
        let action: String
        switch team.longTermGoal {
        case .teamHelp: action = "helping " + (try easyClientName(team.teammate, capacity: capacity))
        case .teamAccompany: action = "accompanying " + (try easyClientName(team.teammate, capacity: capacity))
        case .defendKeyArea: action = "defending " + (try botGoalName(team.goal.number, capacity: capacity))
        case .getItem: action = "getting item " + (try botGoalName(team.goal.number, capacity: capacity))
        case .kill: action = "killing " + (try clientName(Int(team.goal.entity), capacity: capacity))
        case .camp, .campOrder: action = "camping"
        case .patrol: action = "patrolling"
        case .getFlag: action = "capturing flag"
        case .rushBase: action = "rushing base"
        case .returnFlag: action = "returning flag"
        case .attackEnemyBase: action = "attacking the enemy base"
        case .harvest: action = "harvesting"
        case .makeLoveUnder, .makeLoveOnTop, nil:
            if isReport {
                action = "roaming"
            } else {
                let goal = try topBotGoal(bots.states[client].goalState) ?? BotGoal()
                action = "roaming " + (try botGoalName(goal.number, capacity: capacity))
            }
        }
        return isReport ? action : String(gameBytes: action.gameBytes.prefix(capacity - 1))
    }
}
