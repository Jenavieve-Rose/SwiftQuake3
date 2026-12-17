// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`AIEnter_Intermission`, `AINode_Intermission`, `AIEnter_Observer`,
// `AINode_Observer`, `AIEnter_Stand`, `AINode_Stand`, `AIEnter_Respawn`, `AINode_Respawn`)

import Quake3Foundation

extension NativeGame {
    /// Moves a bot to the intermission: resets its state and says its end-of-level chat, if it has one
    /// (`AIEnter_Intermission`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: Why, for the log of node switches.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func enterIntermission(_ client: Int, reason: String) throws(EngineError) {
        try recordNodeSwitch(client, node: "intermission", text: "", reason: reason)
        try resetBotState(client)
        if try chatEndLevel(client) {
            try enterBotChat(bots.states[client].chatState, client: 0, to: chatDestination(of: client))
        }
        bots.states[client].node = .intermission
    }

    /// Waits out the intermission, then stands to say the start-of-level chat or for two seconds
    /// (`AINode_Intermission`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true`: the node always finishes the frame.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runIntermission(_ client: Int) throws(EngineError) -> Bool {
        if try !isAtIntermission(client) {
            if try chatStartLevel(client) {
                bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
            } else {
                bots.states[client].timers.stand = bots.floatTime + 2
            }
            try enter(.stand, of: client, reason: "intermission: chat")
        }
        return true
    }

    /// Moves a bot to watching as a spectator, with its state reset (`AIEnter_Observer`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: Why, for the log of node switches.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func enterObserver(_ client: Int, reason: String) throws(EngineError) {
        try recordNodeSwitch(client, node: "observer", text: "", reason: reason)
        try resetBotState(client)
        bots.states[client].node = .observer
    }

    /// Watches until the bot is no longer a spectator, then stands (`AINode_Observer`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true`: the node always finishes the frame.
    /// - Throws: `EngineError` when another part of the bot AI fails.
    mutating func runObserver(_ client: Int) throws(EngineError) -> Bool {
        if try !isBotObserver(client) { try enter(.stand, of: client, reason: "observer: left observer") }
        return true
    }

    /// Moves a bot to standing still, looking for enemies a second later (`AIEnter_Stand`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: Why, for the log of node switches.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func enterStand(_ client: Int, reason: String) throws(EngineError) {
        try recordNodeSwitch(client, node: "stand", text: "", reason: reason)
        bots.states[client].timers.standFindEnemy = bots.floatTime + 1
        bots.states[client].node = .stand
    }

    /// Stands typing a chat until its time is up, then says it and seeks its goal (`AINode_Stand`).
    ///
    /// A bot hurt while it types may say something about that instead, and a bot that finds an enemy, which it
    /// looks for once a second, fights.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot left to fight or seek; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runStand(_ client: Int) throws(EngineError) -> Bool {
        let state = bots.states[client]
        if state.lastFrameHealth > state.inventory[BotInventory.health] {
            if try chatHitTalking(client) {
                bots.states[client].timers.standFindEnemy = bots.floatTime + (try chatTime(client)) + 0.1
                bots.states[client].timers.stand = bots.floatTime + (try chatTime(client)) + 0.1
            }
        }
        if bots.states[client].timers.standFindEnemy < bots.floatTime {
            if try findEnemy(client, current: -1) {
                try enter(.battleFight, of: client, reason: "stand: found enemy")
                return false
            }
            bots.states[client].timers.standFindEnemy = bots.floatTime + 1
        }
        try botTalk(client)
        if bots.states[client].timers.stand < bots.floatTime {
            try enterBotChat(bots.states[client].chatState, client: 0, to: chatDestination(of: client))
            try enter(.seekLongTermGoal, of: client, reason: "stand: time out")
            return false
        }
        return true
    }

    /// Moves a dead bot to waiting to respawn: resets its movement and goals and says its death chat, if it
    /// has one (`AIEnter_Respawn`).
    ///
    /// A bot that chats respawns when it has typed the chat; one that doesn't waits one to two seconds.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: Why, for the log of node switches.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func enterRespawn(_ client: Int, reason: String) throws(EngineError) {
        try recordNodeSwitch(client, node: "respawn", text: "", reason: reason)
        let state = bots.states[client]
        try resetBotMoveState(state.moveState)
        try resetBotGoalState(state.goalState)
        try resetBotAvoidGoals(state.goalState)
        try resetBotAvoidReachabilities(state.moveState)
        if try chatDeath(client) {
            bots.states[client].timers.respawn = bots.floatTime + (try chatTime(client))
            bots.states[client].timers.respawnChat = bots.floatTime
        } else {
            bots.states[client].timers.respawn = bots.floatTime + 1 + random.fraction()
            bots.states[client].timers.respawnChat = 0
        }
        bots.states[client].isWaitingToRespawn = false
        bots.states[client].node = .respawn
    }

    /// Waits to respawn, presses to respawn, and seeks a goal once alive (`AINode_Respawn`).
    ///
    /// A bot with a death chat says it when it presses, forgets its enemy, and shows itself typing from half a
    /// second after it started.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true`: the node always finishes the frame.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runRespawn(_ client: Int) throws(EngineError) -> Bool {
        if bots.states[client].isWaitingToRespawn {
            if try !isBotDead(client) {
                try enter(.seekLongTermGoal, of: client, reason: "respawn: respawned")
            } else {
                try botRespawn(client)
            }
        } else if bots.states[client].timers.respawn < bots.floatTime {
            bots.states[client].isWaitingToRespawn = true
            try botRespawn(client)
            if bots.states[client].timers.respawnChat != 0 {
                try enterBotChat(bots.states[client].chatState, client: 0, to: chatDestination(of: client))
                bots.states[client].enemy = -1
            }
        }
        let respawnChatTime = bots.states[client].timers.respawnChat
        if respawnChatTime != 0, respawnChatTime < bots.floatTime - 0.5 { try botTalk(client) }
        return true
    }
}
