// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotDeathmatchAI`, `BotSetupDeathmatchAI`, `BotShutdownDeathmatchAI`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The bot inventory slot of health (`INVENTORY_HEALTH`, `inv.h`).
    private static let healthInventory = 29

    /// Runs a bot's deathmatch AI for one think (`BotDeathmatchAI`).
    ///
    /// A bot set up this frame first gets its gender, team, chat gender and chat name. Then, outside the
    /// intermission, it updates its teleport time and inventory and looks at its snapshot and air; it reads its
    /// console messages; it runs the team AI unless it is watching; it may greet the game in its first eight
    /// seconds; and it runs its AI nodes until one ends the think, at most 50 switches.
    ///
    /// ```swift
    /// try runDeathmatchAI(client, thinkTime: thinkTime)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - thinkTime: The time since the bot last thought, in seconds; the nodes read it from the bot's state.
    /// - Throws: `EngineError` when the engine, the bot library or an AI node fails.
    mutating func runDeathmatchAI(_ client: Int, thinkTime: Float) throws(EngineError) {
        if bots.states[client].setupCount > 0 {
            bots.states[client].setupCount -= 1
            if bots.states[client].setupCount > 0 { return }
            try finishBotSetup(client)
        }
        let now = bots.floatTime
        bots.states[client].flags.remove(.idealViewSet)
        if !(try isAtIntermission(client)) {
            try setTeleportTime(client)
            try updateInventory(client)
            try checkSnapshot(client)
            try checkAir(client)
        }
        try checkConsoleMessages(client)
        if !(try isAtIntermission(client)), !(try isBotObserver(client)) { try runTeamAI(client) }
        if bots.states[client].node == nil {
            try enter(.seekLongTermGoal, of: client, reason: "BotDeathmatchAI: no ai node")
        }
        // The bot entered the game less than eight seconds ago.
        if !bots.states[client].hasEnterGameChat && bots.states[client].enterGameTime > now - 8 {
            if try chatEnterGame(client) {
                bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
                try enter(.stand, of: client, reason: "BotDeathmatchAI: chat enter game")
            }
            bots.states[client].hasEnterGameChat = true
        }
        try resetNodeSwitches()
        var switches = 0
        while switches < BotAIState.nodeSwitchCapacity {
            if try runNode(of: client) { break }
            switches += 1
        }
        // The bot removed itself.
        if !bots.states[client].isInUse { return }
        if switches >= BotAIState.nodeSwitchCapacity {
            try dumpBotGoalStack(bots.states[client].goalState)
            try dumpBotAvoidGoals(bots.states[client].goalState)
            try dumpNodeSwitches(of: client)
            let name = try clientName(bots.states[client].client, capacity: 144)
            try botPrint(
                .error, "%s at %1.1f switched more than %d AI nodes\n", .string(name), .float(bots.floatTime),
                .integer(Int32(BotAIState.nodeSwitchCapacity)))
        }
        bots.states[client].lastFrameHealth = bots.states[client].inventory[Self.healthInventory]
        bots.states[client].lastHitCount =
            bots.states[client].currentPlayerState.persistent[
                PersistentStatistic.hits.rawValue]
    }

    /// Finishes setting a bot up on its first think, as the start of `BotDeathmatchAI` does.
    ///
    /// The bot's character gives its `sex` in its user info and its chat gender; it joins its team unless the
    /// map restarted or the game is a tournament; and its chat gets its name.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the engine or the bot library fails.
    private mutating func finishBotSetup(_ client: Int) throws(EngineError) {
        let state = bots.states[client]
        let gender = try characteristicText(state.character, .gender, capacity: 144)
        var information = try InfoString(try services.userInfo(of: state.client))
        setInformation(&information, "sex", gender)
        try services.setUserInfo(information.text, of: state.client)
        if !state.isMapRestarting && variable(.gameType).integer != GameType.tournament.rawValue {
            try botCommand(state.client, Self.cutToBuffer("team \(state.settings.team)", capacity: 144))
        }
        let chatGender: BotChatGender
        switch gender.gameBytes.first {
        case UInt8(ascii: "m"): chatGender = .male
        case UInt8(ascii: "f"): chatGender = .female
        default: chatGender = .genderless
        }
        try setBotChatGender(state.chatState, chatGender)
        let name = try clientName(state.client, capacity: 144)
        try setBotChatName(state.chatState, name, client: state.client)
        bots.states[client].lastFrameHealth = state.inventory[Self.healthInventory]
        bots.states[client].lastHitCount = state.currentPlayerState.persistent[PersistentStatistic.hits.rawValue]
        bots.states[client].setupCount = 0
        try setUpAlternativeRouteGoals()
    }

    /// Sets the deathmatch AI up for a level (`BotSetupDeathmatchAI`).
    ///
    /// It reads the game type and player count, registers the bot variables of `ai_dmq3.c`, finds the flags in
    /// capture the flag, finds the highest map model index for ``handleBlocking(_:result:activate:)``, and
    /// empties the waypoint pool.
    ///
    /// ```swift
    /// try setUpDeathmatchAI()
    /// ```
    ///
    /// - Throws: `EngineError` when the engine or the bot library fails.
    mutating func setUpDeathmatchAI() throws(EngineError) {
        bots.gameType = services.variableInteger("g_gametype")
        bots.maximumClients = services.variableInteger("sv_maxclients")
        bots.variables.rocketJump = try services.registerVariable(named: "bot_rocketjump", defaultValue: "1", flags: [])
        bots.variables.grapple = try services.registerVariable(named: "bot_grapple", defaultValue: "0", flags: [])
        bots.variables.fastChat = try services.registerVariable(named: "bot_fastchat", defaultValue: "0", flags: [])
        bots.variables.noChat = try services.registerVariable(named: "bot_nochat", defaultValue: "0", flags: [])
        bots.variables.testReplyChat = try services.registerVariable(
            named: "bot_testrchat", defaultValue: "0", flags: [])
        bots.variables.challenge = try services.registerVariable(named: "bot_challenge", defaultValue: "0", flags: [])
        bots.variables.predictObstacles = try services.registerVariable(
            named: "bot_predictobstacles", defaultValue: "1", flags: [])
        bots.variables.singlePlayerSkill = try services.registerVariable(
            named: "g_spSkill", defaultValue: "2", flags: [])
        if bots.gameType == GameType.captureTheFlag.rawValue {
            if let flag = try levelItemGoal(after: -1, classname: "Red Flag")?.goal {
                bots.redFlag = flag
            } else {
                try botPrint(.warning, "CTF without Red Flag\n")
            }
            if let flag = try levelItemGoal(after: -1, classname: "Blue Flag")?.goal {
                bots.blueFlag = flag
            } else {
                try botPrint(.warning, "CTF without Blue Flag\n")
            }
        }
        bots.maximumModelIndex = 0
        var mapEntity = try nextMapEntity(after: 0)
        while mapEntity != 0 {
            if let model = try mapEntityValue(mapEntity, key: "model", capacity: 128),
                model.gameBytes.first == UInt8(ascii: "*")
            {
                let number = QVMLibrary.integer(from: String(gameBytes: model.gameBytes.dropFirst()))
                if number > bots.maximumModelIndex { bots.maximumModelIndex = number }
            }
            mapEntity = try nextMapEntity(after: mapEntity)
        }
        try initializeWaypoints()
    }

    /// Shuts the deathmatch AI down for a level (`BotShutdownDeathmatchAI`).
    ///
    /// The alternative route goals are set up again on the next level.
    ///
    /// - Throws: Nothing at present; the signature matches the setup call.
    mutating func shutDownDeathmatchAI() throws(EngineError) {
        bots.areAlternativeRouteGoalsSetUp = false
    }
}
