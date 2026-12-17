// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotAIStartFrame`, `BotAIRegularUpdate`, `BotAI`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The most milliseconds between a bot's AI frames; `bot_thinktime` is set back to it (`200`).
    static let longestBotThinkTime: Int32 = 200

    /// The seconds between the goal AI's updates of the level's items (`0.3` in `BotAIRegularUpdate`).
    static let botItemUpdateInterval = Float(0.3)

    /// Runs the bots for one server frame, and returns whether the area awareness system was ready
    /// (`BotAIStartFrame`).
    ///
    /// The frame spawns queued bots, then, once a think time has passed, starts the library's frame and gives it
    /// every entity; each bot thinks when its own residual reaches the think time; and every connected bot sends a
    /// user command made from its input each frame.
    ///
    /// ```swift
    /// let answer = try startBotAIFrame(time: levelTime) ? 1 : 0
    /// ```
    ///
    /// - Parameter time: The server's time, in milliseconds.
    /// - Returns: `false` when the library has no areas loaded once a frame needs them; otherwise, `true`.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func startBotAIFrame(time: Int32) throws(EngineError) -> Bool {
        try checkBotSpawn()
        try services.update(&bots.variables.rocketJump)
        try services.update(&bots.variables.grapple)
        try services.update(&bots.variables.fastChat)
        try services.update(&bots.variables.noChat)
        try services.update(&bots.variables.testReplyChat)
        try services.update(&bots.variables.thinkTime)
        try services.update(&bots.variables.memoryDump)
        try services.update(&bots.variables.saveRoutingCache)
        try services.update(&bots.variables.pause)
        try services.update(&bots.variables.report)
        if bots.variables.report.integer != 0 { try updateBotInformationStrings() }
        if bots.variables.pause.integer != 0 {
            for client in bots.states.indices where isConnectedBot(client) {
                bots.states[client].lastUserCommand.forward = 0
                bots.states[client].lastUserCommand.right = 0
                bots.states[client].lastUserCommand.up = 0
                bots.states[client].lastUserCommand.buttons = 0
                bots.states[client].lastUserCommand.serverTime = time
                try sendBotUserCommand(bots.states[client].lastUserCommand, of: bots.states[client].client)
            }
            return true
        }
        if bots.variables.memoryDump.integer != 0 {
            setBotLibraryVariable("memorydump", to: "1")
            try services.setVariable("bot_memorydump", to: "0")
        }
        if bots.variables.saveRoutingCache.integer != 0 {
            setBotLibraryVariable("saveroutingcache", to: "1")
            try services.setVariable("bot_saveroutingcache", to: "0")
        }
        try interbreed()
        let configuredThinkTime = bots.variables.thinkTime.integer
        if configuredThinkTime > Self.longestBotThinkTime { try services.setVariable("bot_thinktime", to: "200") }
        if configuredThinkTime != bots.lastThinkTime {
            bots.lastThinkTime = configuredThinkTime
            scheduleBotThink()
        }
        let elapsed = time &- bots.frameTime
        bots.frameTime = time
        bots.libraryResidual &+= elapsed
        let thinkTime = elapsed > configuredThinkTime ? elapsed : configuredThinkTime
        if bots.libraryResidual >= thinkTime {
            bots.libraryResidual -= thinkTime
            try startBotLibraryFrame(time: Float(time) / 1000)
            guard try isNavigationInitialized() else { return false }
            try updateBotLibraryEntities()
            try regularBotUpdate()
        }
        bots.floatTime = try navigationTime()
        for client in bots.states.indices where bots.states[client].isAllocated && bots.states[client].isInUse {
            bots.states[client].thinkResidual &+= elapsed
            guard bots.states[client].thinkResidual >= thinkTime else { continue }
            bots.states[client].thinkResidual -= thinkTime
            guard try isNavigationInitialized() else { return false }
            if clients[client].persistent.connection == .connected {
                try runBotAI(client, thinkTime: Float(thinkTime) / 1000)
            }
        }
        for client in bots.states.indices where isConnectedBot(client) {
            try updateBotInput(client, time: time, elapsed: elapsed)
            try sendBotUserCommand(bots.states[client].lastUserCommand, of: bots.states[client].client)
        }
        return true
    }

    /// Returns `true` if a client slot holds a bot that is set up and connected; otherwise, `false`.
    ///
    /// - Parameter client: The client number.
    /// - Returns: `true` for a set-up bot whose client is connected; otherwise, `false`.
    private func isConnectedBot(_ client: Int) -> Bool {
        bots.states[client].isAllocated && bots.states[client].isInUse
            && clients[client].persistent.connection == .connected
    }

    /// Gives the bot library every entity it should see, and tells it the others are gone (the entity loop of
    /// `BotAIStartFrame`).
    ///
    /// The library doesn't see free, unlinked or hidden entities, missiles other than the grappling hook, or
    /// events. A client's angles are its trajectory's, others' the server's current angles.
    ///
    /// - Throws: `EngineError` when the library fails.
    private mutating func updateBotLibraryEntities() throws(EngineError) {
        for number in entities.indices {
            try updateBotLibraryEntity(number, state: botEntityState(number))
        }
    }

    /// Returns what the bot library sees of an entity, or `nil` for one it shouldn't see.
    ///
    /// - Parameter number: The entity's number.
    /// - Returns: The state, with id's choice of angles and solidity.
    private func botEntityState(_ number: Int) -> BotEntityState? {
        let entity = entities[number]
        guard entity.isInUse, entity.shared.isLinked, !entity.shared.serverFlags.contains(.noClient) else {
            return nil
        }
        if entity.state.entityType == EntityType.missile.rawValue,
            entity.state.weapon != Weapon.grapplingHook.rawValue
        {
            return nil
        }
        guard entity.state.entityType <= EntityType.events.rawValue else { return nil }
        var state = BotEntityState()
        state.origin = entity.shared.origin
        state.angles = number < Self.clientLimit ? entity.state.rotation.base : entity.shared.angles
        state.oldOrigin = entity.state.origin2
        state.mins = entity.shared.minimums
        state.maxs = entity.shared.maximums
        state.type = entity.state.entityType
        state.flags = entity.state.entityFlags
        state.solid = entity.shared.isMapModel ? BotEntityState.solidModel : BotEntityState.solidBox
        state.groundEntity = entity.state.groundEntity
        state.modelIndex = entity.state.modelIndex
        state.modelIndex2 = entity.state.modelIndex2
        state.frame = entity.state.frame
        state.event = entity.state.event
        state.eventParameter = entity.state.eventParameter
        state.powerups = entity.state.powerups
        state.legsAnimation = entity.state.legsAnimation
        state.torsoAnimation = entity.state.torsoAnimation
        state.weapon = entity.state.weapon
        return state
    }

    /// Has the goal AI update the level's items every 0.3 seconds of the library's time (`BotAIRegularUpdate`).
    ///
    /// - Throws: `EngineError` when the library fails.
    private mutating func regularBotUpdate() throws(EngineError) {
        guard bots.regularUpdateTime < bots.floatTime else { return }
        try updateBotEntityItems()
        bots.regularUpdateTime = bots.floatTime + Self.botItemUpdateInterval
    }

    /// Runs one AI frame of a bot: reads its player state and the server's commands to it, then runs the
    /// deathmatch AI and selects its weapon (`BotAI`).
    ///
    /// The deathmatch AI works in absolute angles, so the player's delta angles are added before and taken off
    /// after.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - thinkTime: The frame's length, in seconds.
    /// - Returns: `true` if the bot ran; `false` for a slot that isn't set up, after printing why.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    @discardableResult
    mutating func runBotAI(_ client: Int, thinkTime: Float) throws(EngineError) -> Bool {
        try resetBotInput(client)
        guard bots.states[client].isAllocated, bots.states[client].isInUse else {
            try botPrint(.fatal, "BotAI: client %d is not setup\n", .integer(Int32(client)))
            return false
        }
        if let state = botClientState(client) { bots.states[client].currentPlayerState = state }
        while let command = try botServerCommand(of: client, capacity: Self.tokenCapacity) {
            try queueServerCommand(command, of: client)
        }
        addDeltaAngles(client, sign: 1)
        bots.states[client].localTime += thinkTime
        bots.states[client].thinkTime = thinkTime
        let playerState = bots.states[client].currentPlayerState
        bots.states[client].origin = playerState.origin
        bots.states[client].eye = playerState.origin
        bots.states[client].eye.z += Float(playerState.viewHeight)
        bots.states[client].area = try botPointArea(bots.states[client].origin)
        try runDeathmatchAI(client, thinkTime: thinkTime)
        try botSelectWeapon(bots.states[client].client, bots.states[client].weapon)
        addDeltaAngles(client, sign: -1)
        return true
    }

    /// Queues a print or chat the server sent a bot on its console, without colours or the quotes around it
    /// (the command loop of `BotAI`).
    ///
    /// Commands without arguments, `cs`, `scores` and the rest are dropped, as id does.
    ///
    /// - Parameters:
    ///   - command: The server command, such as `chat "Sarge: hi"`.
    ///   - client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    private mutating func queueServerCommand(_ command: String, of client: Int) throws(EngineError) {
        let bytes = command.gameBytes
        guard let space = bytes.firstIndex(of: UInt8(ascii: " ")) else { return }
        let name = String(gameBytes: bytes[..<space])
        var text = Self.withoutColourEscapes(Array(bytes[(space + 1)...]))
        let kind: BotConsoleMessageKind
        if name.matchesIgnoringCase("print") {
            kind = .normal
        } else if name.matchesIgnoringCase("chat") || name.matchesIgnoringCase("tchat") {
            kind = .chat
        } else {
            return
        }
        if !text.isEmpty { text.removeFirst() }
        if !text.isEmpty { text.removeLast() }
        try queueBotConsoleMessage(bots.states[client].chatState, kind: kind, String(gameBytes: text))
    }

    /// Returns text without colour escapes or the byte 0x7F (`RemoveColorEscapeSequences`).
    ///
    /// id compares a signed `char` with `0x7E`, so bytes from 0x80 up are kept.
    ///
    /// ```swift
    /// NativeGame.withoutColourEscapes(Array("^1Red".utf8))  // "Red"
    /// ```
    ///
    /// - Parameter bytes: The text's bytes.
    /// - Returns: The bytes kept.
    static func withoutColourEscapes(_ bytes: [UInt8]) -> [UInt8] {
        var kept: [UInt8] = []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            let next = index + 1 < bytes.count ? bytes[index + 1] : 0
            if byte == UInt8(ascii: "^"), next != 0, next != UInt8(ascii: "^") {
                index += 2
                continue
            }
            if byte != 0x7F { kept.append(byte) }
            index += 1
        }
        return kept
    }
}
