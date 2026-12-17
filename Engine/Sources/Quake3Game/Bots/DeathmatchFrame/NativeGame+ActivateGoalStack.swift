// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotPopFromActivateGoalStack`, `BotPushOntoActivateGoalStack`,
// `BotClearActivateGoalStack`, `BotEnableActivateGoalAreas`, `BotIsGoingToActivateEntity`, `BotGoForActivateGoal`,
// `BotPrintActivateGoalInfo`)

import Quake3BotLibrary
import Quake3Foundation

extension BotState {
    /// The goal on top of the bot's activate stack, or `nil` for an empty stack (`bs->activatestack`).
    ///
    /// Setting it writes the slot the stack's top names; setting `nil` or setting an empty stack does nothing.
    /// The activate node (`AINode_Seek_ActivateEntity`, `ai_dmnet.c`) reads and changes the top through this.
    ///
    /// ```swift
    /// bots.states[client].topActivateGoal?.time = 0
    /// ```
    var topActivateGoal: BotActivateGoal? {
        get { activateStack.map { activateGoalSlots[$0] } }
        set {
            guard let slot = activateStack, let newValue else { return }
            activateGoalSlots[slot] = newValue
        }
    }

    /// Puts a goal on top of the bot's activate stack; returns whether a slot was free (the slot handling of
    /// `BotPushOntoActivateGoalStack`).
    ///
    /// The goal takes the free slot let go longest ago, the first of equals; a slot let go more than 9,999
    /// seconds in the future never counts as free.
    ///
    /// ```swift
    /// var state = BotState()
    /// state.pushActivateGoal(goal, now: 12)  // true: the goal is in slot 0
    /// ```
    ///
    /// - Parameters:
    ///   - goal: The goal to push.
    ///   - now: The AI's time, ``BotAIState/floatTime``.
    /// - Returns: `true` if the goal is on the stack; otherwise, `false`.
    @discardableResult
    mutating func pushActivateGoal(_ goal: BotActivateGoal, now: Float) -> Bool {
        var best: Int?
        var bestTime = now + 9999
        for (slot, candidate) in activateGoalSlots.enumerated()
        where !candidate.isInUse && candidate.justUsedTime < bestTime {
            bestTime = candidate.justUsedTime
            best = slot
        }
        guard let best else { return false }
        var pushed = goal
        pushed.isInUse = true
        pushed.next = activateStack
        activateGoalSlots[best] = pushed
        activateStack = best
        return true
    }

    /// Takes the goal on top of the bot's activate stack off it, keeping it in its slot with the time it was
    /// let go (the slot handling of `BotPopFromActivateGoalStack`).
    ///
    /// The caller switches the goal's routing areas back on first.
    ///
    /// - Parameter now: The AI's time, ``BotAIState/floatTime``.
    mutating func releaseTopActivateGoal(now: Float) {
        guard let slot = activateStack else { return }
        activateGoalSlots[slot].isInUse = false
        activateGoalSlots[slot].justUsedTime = now
        activateStack = activateGoalSlots[slot].next
    }

    /// Returns `true` if the bot is busy activating an entity or let it go less than two seconds ago;
    /// otherwise, `false` (`BotIsGoingToActivateEntity`).
    ///
    /// ```swift
    /// if !state.isGoingToActivate(entity: goal.goal.entity, now: bots.floatTime) { … }
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The game entity to activate.
    ///   - now: The AI's time, ``BotAIState/floatTime``.
    /// - Returns: `true` if a goal on the stack whose time hasn't run out, or a goal let go in the last two
    ///   seconds, activates `entity`; otherwise, `false`.
    func isGoingToActivate(entity: Int32, now: Float) -> Bool {
        var slot = activateStack
        while let current = slot {
            let goal = activateGoalSlots[current]
            slot = goal.next
            if goal.time < now { continue }
            if goal.goal.entity == entity { return true }
        }
        for goal in activateGoalSlots where !goal.isInUse && goal.goal.entity == entity {
            // The bot went for this goal less than two seconds ago.
            if goal.justUsedTime > now - 2 { return true }
        }
        return false
    }
}

extension NativeGame {
    /// Takes the goal on top of a bot's activate stack off it; returns whether there was one
    /// (`BotPopFromActivateGoalStack`).
    ///
    /// The goal's routing areas are switched back on, and its slot keeps the goal with the time it was let go,
    /// so that ``isGoingToActivateEntity(_:entity:)`` still sees it for two seconds.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Returns: `true` if a goal was taken off; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func popActivateGoal(_ client: Int) throws(EngineError) -> Bool {
        guard let slot = bots.states[client].activateStack else { return false }
        var goal = bots.states[client].activateGoalSlots[slot]
        try enableActivateGoalAreas(&goal, enable: true)
        bots.states[client].activateGoalSlots[slot] = goal
        bots.states[client].releaseTopActivateGoal(now: bots.floatTime)
        return true
    }

    /// Puts a goal on top of a bot's activate stack; returns whether a slot was free
    /// (`BotPushOntoActivateGoalStack`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The goal to push.
    /// - Returns: `true` if the goal is on the stack; otherwise, `false`.
    /// - Throws: Nothing at present; the signature matches the other activate calls.
    mutating func pushActivateGoal(_ client: Int, _ goal: BotActivateGoal) throws(EngineError) -> Bool {
        bots.states[client].pushActivateGoal(goal, now: bots.floatTime)
    }

    /// Takes every goal off a bot's activate stack (`BotClearActivateGoalStack`).
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func clearActivateGoalStack(_ client: Int) throws(EngineError) {
        while bots.states[client].activateStack != nil {
            _ = try popActivateGoal(client)
        }
    }

    /// Switches the routing areas a goal's blocking entity is in on or off (`BotEnableActivateGoalAreas`).
    ///
    /// Nothing happens when the areas are already as asked.
    ///
    /// - Parameters:
    ///   - goal: The goal; its ``BotActivateGoal/areasDisabled`` follows the change.
    ///   - enable: `true` to let routes through the areas again, `false` to keep them out.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func enableActivateGoalAreas(_ goal: inout BotActivateGoal, enable: Bool) throws(EngineError) {
        if goal.areasDisabled == !enable { return }
        for area in goal.areas {
            _ = try enableRoutingArea(area, enable: enable ? 1 : 0)
        }
        goal.areasDisabled = !enable
    }

    /// Returns `true` if a bot is busy activating an entity or let it go less than two seconds ago; otherwise,
    /// `false` (`BotIsGoingToActivateEntity`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - entity: The game entity to activate.
    /// - Returns: The answer of ``BotState/isGoingToActivate(entity:now:)``.
    /// - Throws: Nothing at present; the signature matches the other activate calls.
    func isGoingToActivateEntity(_ client: Int, entity: Int) throws(EngineError) -> Bool {
        bots.states[client].isGoingToActivate(entity: Int32(entity), now: bots.floatTime)
    }

    /// Pushes an activate goal and sends the bot to it; returns whether it went (`BotGoForActivateGoal`).
    ///
    /// A goal without a time gets ten seconds. When the stack is full, the goal's routing areas are switched
    /// back on instead.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The goal, from ``activateGoal(_:entity:)``.
    /// - Returns: `true` if the bot is on its way; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library or a later AI node fails.
    mutating func goForActivateGoal(_ client: Int, _ goal: BotActivateGoal) throws(EngineError) -> Bool {
        var goal = goal
        goal.isInUse = true
        if goal.time == 0 { goal.time = bots.floatTime + 10 }
        goal.startTime = bots.floatTime
        goal.origin = try botEntityInformation(Int(goal.goal.entity)).origin
        if try pushActivateGoal(client, goal) {
            try enter(.seekActivateEntity, of: client, reason: "BotGoForActivateGoal")
            return true
        }
        try enableActivateGoalAreas(&goal, enable: true)
        return false
    }

    /// Makes a bot say what it has to activate, and where from (`BotPrintActivateGoalInfo`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The goal.
    ///   - mapEntity: The map entity to shoot or activate, by its number in the map's entity list.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func printActivateGoalInfo(_ client: Int, _ goal: BotActivateGoal, mapEntity: Int32) throws(EngineError) {
        let number = bots.states[client].client
        let name = try clientName(number, capacity: Self.netNameCapacity)
        let className = try mapEntityValue(mapEntity, key: "classname", capacity: 128) ?? ""
        let action = goal.shoot ? "shoot at a %s from" : "activate a %s at"
        let text = QVMFormat.format(
            "%s: I have to \(action) %1.1f %1.1f %1.1f in area %d\n", .string(name), .string(className),
            .float(goal.goal.origin.x), .float(goal.goal.origin.y), .float(goal.goal.origin.z),
            .integer(goal.goal.area))
        try botSay(number, Self.cutToBuffer(text, capacity: 128))
    }

    /// The size of a player's name buffer, terminating zero included (`MAX_NETNAME`, `g_local.h`).
    static let netNameCapacity = 36

    /// Returns `text` cut as `Com_sprintf` cuts it into a buffer of `capacity` bytes.
    ///
    /// ```swift
    /// NativeGame.cutToBuffer("abcdef", capacity: 4)  // "abc"
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text, one scalar per byte.
    ///   - capacity: The buffer's size, terminating zero included.
    /// - Returns: At most `capacity - 1` bytes of `text`.
    static func cutToBuffer(_ text: String, capacity: Int) -> String {
        let bytes = text.gameBytes
        return bytes.count < capacity ? text : String(gameBytes: bytes.prefix(capacity - 1))
    }
}
