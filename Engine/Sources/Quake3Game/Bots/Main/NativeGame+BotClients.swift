// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotAISetupClient`, `BotAIShutdownClient`, `BotScheduleBotThink`,
// `BotWriteSessionData`, `BotReadSessionData`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The format of a bot's session text: the last team goal's decision maker, type and teammate, then the
    /// goal's area, entity, flags, item and number, origin, mins and maxs (`BotWriteSessionData`).
    static let botSessionFormat = "%i %i %i %i %i %i %i %i %f %f %f %f %f %f %f %f %f"

    /// Gives a bot its character, goal, weapon, chat and move states, and returns whether it worked
    /// (`BotAISetupClient`).
    ///
    /// The first setup of a slot takes the state's size from the module's pool, as id's `G_Alloc` does. A bot kept
    /// over a restart reads its last team goal back from its session variable.
    ///
    /// ```swift
    /// guard try setUpBotClient(client, settings: settings, isRestart: false) else { return false }
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - settings: The character file, skill and team the bot was added with.
    ///   - isRestart: Whether the bot is kept over a restart.
    /// - Returns: `true` if the bot is ready; otherwise, `false`, after printing why.
    /// - Throws: `EngineError` when the pool runs out, the engine or the library fails.
    mutating func setUpBotClient(_ client: Int, settings: BotSettings, isRestart: Bool) throws(EngineError) -> Bool {
        if !bots.states[client].isAllocated {
            try allocate(BotState.memorySize)
            bots.states[client].isAllocated = true
        }
        if bots.states[client].isInUse {
            try botPrint(.fatal, "BotAISetupClient: client %d already setup\n", .integer(Int32(client)))
            return false
        }
        guard try isNavigationInitialized() else {
            try botPrint(.fatal, "AAS not initialized\n")
            return false
        }
        guard let character = try loadBotCharacter(settings.characterFile, skill: settings.skill) else {
            try botPrint(
                .fatal, "couldn't load skill %f from %s\n", .float(settings.skill), .string(settings.characterFile))
            return false
        }
        bots.states[client].character = character
        bots.states[client].settings = settings
        let goalState = try allocateBotGoalState(client: client)
        bots.states[client].goalState = goalState
        let capacity = BotSettings.pathCapacity
        var file = try characteristicText(character, .itemWeights, capacity: capacity)
        guard try loadBotItemWeights(goalState, file: file) == 0 else {
            try freeBotGoalState(goalState)
            return false
        }
        let weaponState = try allocateBotWeaponState()
        bots.states[client].weaponState = weaponState
        file = try characteristicText(character, .weaponWeights, capacity: capacity)
        guard try loadBotWeaponWeights(weaponState, file: file) == 0 else {
            try freeBotGoalState(goalState)
            try freeBotWeaponState(weaponState)
            return false
        }
        let chatState = try allocateBotChatState()
        bots.states[client].chatState = chatState
        file = try characteristicText(character, .chatFile, capacity: capacity)
        let chatName = try characteristicText(character, .chatName, capacity: capacity)
        guard try loadBotChatFile(chatState, file: file, name: chatName) == 0 else {
            try freeBotChatState(chatState)
            try freeBotGoalState(goalState)
            try freeBotWeaponState(weaponState)
            return false
        }
        let gender = try characteristicText(character, .gender, capacity: capacity).gameBytes.first
        switch gender {
        case UInt8(ascii: "f"), UInt8(ascii: "F"): try setBotChatGender(chatState, .female)
        case UInt8(ascii: "m"), UInt8(ascii: "M"): try setBotChatGender(chatState, .male)
        default: try setBotChatGender(chatState, .genderless)
        }
        bots.states[client].isInUse = true
        bots.states[client].client = client
        bots.states[client].entity = client
        bots.states[client].setupCount = 4
        bots.states[client].enterGameTime = bots.floatTime
        bots.states[client].moveState = try allocateBotMoveState()
        bots.states[client].walker = try boundedCharacteristicFloat(character, .walker, minimum: 0, maximum: 1)
        bots.botCount += 1
        if services.variableInteger("bot_testichat") != 0 {
            setBotLibraryVariable("bot_testichat", to: "1")
            try chatTest(client)
        }
        scheduleBotThink()
        if bots.isInterbreeding { try mutateBotGoalFuzzyLogic(goalState, range: 1) }
        if isRestart { readBotSession(client) }
        return true
    }

    /// Frees a bot's library states, saying its goodbye, and clears its slot, and returns whether it was set up
    /// (`BotAIShutdownClient`).
    ///
    /// A bot kept over a restart writes its last team goal to its session variable first.
    ///
    /// ```swift
    /// try shutDownBotClient(client, isRestart: false)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - isRestart: Whether the bot is kept over a restart.
    /// - Returns: `true` if the bot was set up; otherwise, `false`.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    @discardableResult
    mutating func shutDownBotClient(_ client: Int, isRestart: Bool) throws(EngineError) -> Bool {
        guard bots.states[client].isAllocated, bots.states[client].isInUse else { return false }
        if isRestart { try writeBotSession(client) }
        let state = bots.states[client]
        if try chatExitGame(client) { try enterBotChat(state.chatState, client: state.client, to: .everyone) }
        try freeBotMoveState(state.moveState)
        try freeBotGoalState(state.goalState)
        try freeBotChatState(state.chatState)
        try freeBotWeaponState(state.weaponState)
        try freeBotCharacter(state.character)
        try freeWaypoints(client)
        try clearActivateGoalStack(client)
        bots.states[client] = BotState()
        bots.states[client].isAllocated = true
        bots.botCount -= 1
        return true
    }

    /// Spreads the bots' first AI frames over one think time, so that they don't all think in the same server
    /// frame (`BotScheduleBotThink`).
    mutating func scheduleBotThink() {
        var number: Int32 = 0
        for client in bots.states.indices where bots.states[client].isAllocated && bots.states[client].isInUse {
            let share = bots.variables.thinkTime.integer &* number
            bots.states[client].thinkResidual = bots.botCount == 0 ? 0 : share / bots.botCount
            number += 1
        }
    }

    /// Writes a bot's last team goal to `botsession<client>`, for a restart to read back (`BotWriteSessionData`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine can't set the variable.
    private func writeBotSession(_ client: Int) throws(EngineError) {
        let team = bots.states[client].team
        let goal = team.lastGoal
        var arguments: [QVMArgument] = [
            .integer(team.lastGoalDecisionMaker), .integer(team.lastGoalLongTermGoal?.rawValue ?? 0),
            .integer(team.lastGoalTeammate), .integer(goal.area), .integer(goal.entity), .integer(goal.flags.rawValue),
            .integer(goal.itemInfo), .integer(goal.number),
        ]
        for vector in [goal.origin, goal.mins, goal.maxs] {
            arguments += [.float(vector.x), .float(vector.y), .float(vector.z)]
        }
        let text = QVMFormat.format(Self.botSessionFormat, arguments: arguments)
        try services.setVariable("botsession\(client)", to: text)
    }

    /// Reads a bot's last team goal back from `botsession<client>` (`BotReadSessionData`).
    ///
    /// The bytecode's `sscanf` reads every field even past the end of the text, where it finds zeros.
    ///
    /// - Parameter client: The bot's client number.
    private mutating func readBotSession(_ client: Int) {
        var reader = ByteReader(services.variableText("botsession\(client)"))
        var team = bots.states[client].team
        team.lastGoalDecisionMaker = reader.integer()
        team.lastGoalLongTermGoal = LongTermGoal(rawValue: reader.integer())
        team.lastGoalTeammate = reader.integer()
        team.lastGoal.area = reader.integer()
        team.lastGoal.entity = reader.integer()
        team.lastGoal.flags = BotGoalFlags(rawValue: reader.integer())
        team.lastGoal.itemInfo = reader.integer()
        team.lastGoal.number = reader.integer()
        var parts: [Float] = []
        for _ in 0..<9 { parts.append(reader.float(isLeadingPointRead: false)) }
        team.lastGoal.origin = Vector3(parts[0], parts[1], parts[2])
        team.lastGoal.mins = Vector3(parts[3], parts[4], parts[5])
        team.lastGoal.maxs = Vector3(parts[6], parts[7], parts[8])
        bots.states[client].team = team
    }
}
