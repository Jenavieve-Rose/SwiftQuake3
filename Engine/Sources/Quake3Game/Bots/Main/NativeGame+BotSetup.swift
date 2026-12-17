// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotAISetup`, `BotInitLibrary`, `BotAIShutdown`, `BotAILoadMap`, `BotResetState`)

import Quake3Commands
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The size of the buffer for a variable's text in `BotInitLibrary`, with its zero byte.
    static let botLibraryBufferCapacity = 144

    /// Registers the bot AI's variables and, for a new level, sets the bot library up, and returns whether it
    /// worked (`BotAISetup`).
    ///
    /// A restart keeps the library and the bots, so it only registers the variables.
    ///
    /// ```swift
    /// _ = try setUpBotAI(isRestart: isRestart)
    /// ```
    ///
    /// - Parameter isRestart: Whether the level restarts (`map_restart`).
    /// - Returns: `true` if the library is set up; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    @discardableResult
    mutating func setUpBotAI(isRestart: Bool) throws(EngineError) -> Bool {
        let cheat: ConsoleVariableFlags = [.cheat]
        bots.variables.thinkTime = try services.registerVariable(
            named: "bot_thinktime", defaultValue: "100", flags: cheat)
        bots.variables.memoryDump = try services.registerVariable(
            named: "bot_memorydump", defaultValue: "0", flags: cheat)
        bots.variables.saveRoutingCache = try services.registerVariable(
            named: "bot_saveroutingcache", defaultValue: "0", flags: cheat)
        bots.variables.pause = try services.registerVariable(named: "bot_pause", defaultValue: "0", flags: cheat)
        bots.variables.report = try services.registerVariable(named: "bot_report", defaultValue: "0", flags: cheat)
        bots.variables.testSolid = try services.registerVariable(
            named: "bot_testsolid", defaultValue: "0", flags: cheat)
        bots.variables.testClusters = try services.registerVariable(
            named: "bot_testclusters", defaultValue: "0", flags: cheat)
        bots.variables.developer = try services.registerVariable(
            named: "bot_developer", defaultValue: "0", flags: cheat)
        bots.variables.interbreedCharacter = try services.registerVariable(
            named: "bot_interbreedchar", defaultValue: "", flags: [])
        bots.variables.interbreedBots = try services.registerVariable(
            named: "bot_interbreedbots", defaultValue: "10", flags: [])
        bots.variables.interbreedCycle = try services.registerVariable(
            named: "bot_interbreedcycle", defaultValue: "20", flags: [])
        bots.variables.interbreedWrite = try services.registerVariable(
            named: "bot_interbreedwrite", defaultValue: "", flags: [])
        if isRestart { return true }
        bots.states = [BotState](repeating: BotState(), count: bots.states.count)
        return try initialiseBotLibrary() == 0
    }

    /// Gives the bot library the engine's settings, then sets it up, and returns its status (`BotInitLibrary`).
    ///
    /// id passes the game type's text as the library's `log` too, since the buffer still holds it.
    ///
    /// - Returns: The library's `BLERR_*` status, 0 when it worked.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func initialiseBotLibrary() throws(EngineError) -> Int32 {
        var buffer = botLibraryBuffer("sv_maxclients")
        setBotLibraryVariable("maxclients", to: buffer.isEmpty ? "8" : buffer)
        setBotLibraryVariable("maxentities", to: String(EntityState.maximumCount))
        let copies = [
            ("sv_mapChecksum", "sv_mapChecksum"), ("max_aaslinks", "max_aaslinks"),
            ("max_levelitems", "max_levelitems"),
        ]
        for (variable, libraryVariable) in copies {
            buffer = botLibraryBuffer(variable)
            if !buffer.isEmpty { setBotLibraryVariable(libraryVariable, to: buffer) }
        }
        buffer = botLibraryBuffer("g_gametype")
        if buffer.isEmpty { buffer = "0" }
        setBotLibraryVariable("g_gametype", to: buffer)
        setBotLibraryVariable("bot_developer", to: bots.variables.developer.text)
        setBotLibraryVariable("log", to: buffer)
        if !botLibraryBuffer("bot_nochat").isEmpty { setBotLibraryVariable("nochat", to: "0") }
        let options = [
            ("bot_visualizejumppads", "bot_visualizejumppads"), ("bot_forceclustering", "forceclustering"),
            ("bot_forcereachability", "forcereachability"), ("bot_forcewrite", "forcewrite"),
            ("bot_aasoptimize", "aasoptimize"), ("bot_saveroutingcache", "saveroutingcache"),
        ]
        for (variable, libraryVariable) in options {
            buffer = botLibraryBuffer(variable)
            if !buffer.isEmpty { setBotLibraryVariable(libraryVariable, to: buffer) }
        }
        buffer = botLibraryBuffer("bot_reloadcharacters")
        setBotLibraryVariable("bot_reloadcharacters", to: buffer.isEmpty ? "0" : buffer)
        for (variable, libraryVariable) in [("fs_basepath", "basedir"), ("fs_game", "gamedir"), ("fs_cdpath", "cddir")]
        {
            buffer = botLibraryBuffer(variable)
            if !buffer.isEmpty { setBotLibraryVariable(libraryVariable, to: buffer) }
        }
        return try setUpBotLibrary()
    }

    /// Returns a console variable's text cut to the buffer in `BotInitLibrary` (`trap_Cvar_VariableStringBuffer`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The text, at most 143 bytes.
    private func botLibraryBuffer(_ name: String) -> String {
        String(gameBytes: services.variableText(name).gameBytes.prefix(Self.botLibraryBufferCapacity - 1))
    }

    /// Shuts the bots down for a restart, saving each one's session, or shuts the bot library down
    /// (`BotAIShutdown`).
    ///
    /// ```swift
    /// try shutDownBotAI(isRestart: isRestart)
    /// ```
    ///
    /// - Parameter isRestart: Whether the level restarts (`map_restart`).
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func shutDownBotAI(isRestart: Bool) throws(EngineError) {
        guard isRestart else {
            try shutDownBotLibrary()
            return
        }
        for client in bots.states.indices where bots.states[client].isInUse {
            try shutDownBotClient(bots.states[client].client, isRestart: isRestart)
        }
    }

    /// Loads a new level's map into the bot library, then resets every bot and the deathmatch AI
    /// (`BotAILoadMap`).
    ///
    /// ```swift
    /// try loadBotAIMap(isRestart: isRestart)
    /// ```
    ///
    /// - Parameter isRestart: Whether the level restarts, which keeps the library's map.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func loadBotAIMap(isRestart: Bool) throws(EngineError) {
        if !isRestart {
            let mapName = try services.registerVariable(
                named: "mapname", defaultValue: "", flags: [.serverInfo, .readOnly])
            try loadBotLibraryMap(mapName.text)
        }
        for client in bots.states.indices where bots.states[client].isInUse {
            try resetBotState(client)
            bots.states[client].setupCount = 4
        }
        try setUpDeathmatchAI()
    }

    /// Clears a bot's state for the intermission, observing or a new level, keeping its identity, settings, player
    /// state and library states, which it resets (`BotResetState`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func resetBotState(_ client: Int) throws(EngineError) {
        let old = bots.states[client]
        try freeWaypoints(client)
        var state = BotState()
        state.isAllocated = old.isAllocated
        state.moveState = old.moveState
        state.goalState = old.goalState
        state.chatState = old.chatState
        state.weaponState = old.weaponState
        state.currentPlayerState = old.currentPlayerState
        state.settings = old.settings
        state.isInUse = old.isInUse
        state.client = old.client
        state.entity = old.entity
        state.character = old.character
        state.enterGameTime = old.enterGameTime
        bots.states[client] = state
        if let moveState = state.moveState { try resetBotMoveState(moveState) }
        if let goalState = state.goalState { try resetBotGoalState(goalState) }
        if let weaponState = state.weaponState { try resetBotWeaponState(weaponState) }
        if let goalState = state.goalState { try resetBotAvoidGoals(goalState) }
        if let moveState = state.moveState { try resetBotAvoidReachabilities(moveState) }
    }
}
