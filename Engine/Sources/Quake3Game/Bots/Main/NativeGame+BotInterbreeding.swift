// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotInterbreedBots`, `BotWriteInterbreeded`, `BotInterbreedEndMatch`,
// `BotInterbreeding`)

import Quake3Foundation

extension NativeGame {
    /// Starts interbreeding when `bot_interbreedchar` names a character: a tournament of copies of it whose item
    /// weights evolve between matches (`BotInterbreeding`).
    ///
    /// Outside a tournament it switches the game type and ends the level first; otherwise it removes every bot
    /// and queues `bot_interbreedbots` `addbot` commands.
    ///
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func interbreed() throws(EngineError) {
        try services.update(&bots.variables.interbreedCharacter)
        let character = bots.variables.interbreedCharacter.text
        guard !character.isEmpty else { return }
        guard bots.gameType == GameType.tournament.rawValue else {
            try services.setVariable("g_gametype", to: String(GameType.tournament.rawValue))
            try exitLevel()
            return
        }
        for client in bots.states.indices where bots.states[client].isAllocated && bots.states[client].isInUse {
            try shutDownBotClient(bots.states[client].client, isRestart: false)
        }
        setBotLibraryVariable("bot_reloadcharacters", to: "1")
        var number: Int32 = 0
        while number < bots.variables.interbreedBots.integer {
            let command = QVMFormat.format(
                "addbot %s 4 free %i %s%d\n", .string(character), .integer(number &* 50), .string(character),
                .integer(number))
            services.executeConsoleText(command, timing: .insert)
            number += 1
        }
        try services.setVariable("bot_interbreedchar", to: "")
        bots.isInterbreeding = true
    }

    /// Counts a finished interbreeding match and, every `bot_interbreedcycle` matches, saves the best bot's item
    /// weights and breeds new ones (`BotInterbreedEndMatch`).
    ///
    /// `ExitLevel` calls it first.
    ///
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func endInterbreedingMatch() throws(EngineError) {
        guard bots.isInterbreeding else { return }
        bots.interbreedMatchCount += 1
        guard bots.interbreedMatchCount >= bots.variables.interbreedCycle.integer else { return }
        bots.interbreedMatchCount = 0
        try services.update(&bots.variables.interbreedWrite)
        let file = bots.variables.interbreedWrite.text
        if !file.isEmpty {
            try writeInterbredBot(to: file)
            try services.setVariable("bot_interbreedwrite", to: "")
        }
        try interbreedBots()
    }

    /// Returns each client slot's rank for breeding: two for a kill, less one for a death, -1 without a bot.
    ///
    /// - Returns: The ranks, one for each client slot.
    private func interbreedingRanks() -> [Float] {
        bots.states.map { state in
            state.isAllocated && state.isInUse ? Float(state.kills &* 2 &- state.deaths) : -1
        }
    }

    /// Breeds a child's item weights from two good bots', mutates them, and clears every bot's score
    /// (`BotInterbreedBots`).
    ///
    /// - Throws: `EngineError` when the library fails.
    private mutating func interbreedBots() throws(EngineError) {
        if let (first, second, child) = try geneticParentsAndChild(ranks: interbreedingRanks()) {
            try interbreedBotGoalFuzzyLogic(
                bots.states[first].goalState, bots.states[second].goalState, child: bots.states[child].goalState)
            try mutateBotGoalFuzzyLogic(bots.states[child].goalState, range: 1)
        }
        for client in bots.states.indices where bots.states[client].isAllocated && bots.states[client].isInUse {
            bots.states[client].kills = 0
            bots.states[client].deaths = 0
        }
    }

    /// Saves the item weights of the bot with the best rank above 0 (`BotWriteInterbreeded`).
    ///
    /// - Parameter file: The file to write.
    /// - Throws: `EngineError` when the library fails.
    private mutating func writeInterbredBot(to file: String) throws(EngineError) {
        var bestRank: Float = 0
        var best: Int?
        for (client, rank) in interbreedingRanks().enumerated() where rank > bestRank {
            bestRank = rank
            best = client
        }
        if let best { try saveBotGoalFuzzyLogic(bots.states[best].goalState, file: file) }
    }
}
