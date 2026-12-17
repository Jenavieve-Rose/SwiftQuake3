// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotResetNodeSwitches`, `BotDumpNodeSwitches`, `BotRecordNodeSwitch`, the
// `AIEnter_*` functions as one entry point and the `ainode` call of `BotDeathmatchAI` as another), game/ai_dmnet.h
// (`MAX_NODESWITCHES`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The size of id's buffer for one line of the node-switch log, with its zero byte (`nodeswitch[i]`).
    static let nodeSwitchLineCapacity = 144

    /// The size of id's buffer for a player's name in the node code, with its zero byte (`MAX_NETNAME`).
    static let botNetNameCapacity = 36

    /// The most node switches a bot may make in one AI frame before id prints them (`MAX_NODESWITCHES`).
    static let nodeSwitchLimit: Int32 = 50

    /// Moves a bot to a node of its AI and logs the switch (the `AIEnter_*` functions).
    ///
    /// Each node's entry does what id's `AIEnter_*` function does before it points `ainode` at the node: it logs
    /// the switch with ``recordNodeSwitch(_:node:text:reason:)`` and, for some nodes, resets state, chats or
    /// starts a timer. ``BotNode/battleFight`` enters the ordinary fight; a retreat with no way out enters the
    /// suicidal one through ``enterSuicidalFight(_:reason:)``.
    ///
    /// ```swift
    /// try enter(.seekLongTermGoal, of: client, reason: "BotDeathmatchAI: no ai node")
    /// ```
    ///
    /// - Parameters:
    ///   - node: The node to enter.
    ///   - client: The bot's client number.
    ///   - reason: Why, as id's log of node switches gives it.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func enter(_ node: BotNode, of client: Int, reason: String) throws(EngineError) {
        switch node {
        case .intermission: try enterIntermission(client, reason: reason)
        case .observer: try enterObserver(client, reason: reason)
        case .respawn: try enterRespawn(client, reason: reason)
        case .stand: try enterStand(client, reason: reason)
        case .seekActivateEntity:
            try recordNodeSwitch(client, node: "activate entity", text: "", reason: reason)
            bots.states[client].node = .seekActivateEntity
        case .seekNearbyGoal: try enterSeekGoal(client, node: "seek NBG", reason: reason, entering: .seekNearbyGoal)
        case .seekLongTermGoal:
            try enterSeekGoal(client, node: "seek LTG", reason: reason, entering: .seekLongTermGoal)
        case .battleFight:
            try recordNodeSwitch(client, node: "battle fight", text: "", reason: reason)
            try resetBotLastAvoidReachability(bots.states[client].moveState)
            bots.states[client].node = .battleFight
        case .battleChase:
            try recordNodeSwitch(client, node: "battle chase", text: "", reason: reason)
            bots.states[client].timers.chase = bots.floatTime
            bots.states[client].node = .battleChase
        case .battleRetreat:
            try recordNodeSwitch(client, node: "battle retreat", text: "", reason: reason)
            bots.states[client].node = .battleRetreat
        case .battleNearbyGoal:
            try recordNodeSwitch(client, node: "battle NBG", text: "", reason: reason)
            bots.states[client].node = .battleNearbyGoal
        }
    }

    /// Moves a bot to the fight it keeps up even when it wants to retreat (`AIEnter_Battle_SuicidalFight`).
    ///
    /// id logs it under the ordinary fight's name and sets `BFL_FIGHTSUICIDAL`, which stops
    /// ``runBattleFight(_:)`` from retreating.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: Why, as id's log of node switches gives it.
    /// - Throws: `EngineError` when the library fails.
    mutating func enterSuicidalFight(_ client: Int, reason: String) throws(EngineError) {
        try recordNodeSwitch(client, node: "battle fight", text: "", reason: reason)
        try resetBotLastAvoidReachability(bots.states[client].moveState)
        bots.states[client].node = .battleFight
        bots.states[client].flags.insert(.fightSuicidal)
    }

    /// Runs a bot's current node once, and returns whether the frame is done (the `AINode_*` functions).
    ///
    /// `BotDeathmatchAI` calls it up to ``nodeSwitchLimit`` times a frame, until it returns `true`. A bot with
    /// no node, which id would call through a null pointer, does nothing and finishes the frame.
    ///
    /// ```swift
    /// for _ in 0..<NativeGame.nodeSwitchLimit where try runNode(of: client) { break }
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when the node finished the frame; `false` when it switched and another node runs.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runNode(of client: Int) throws(EngineError) -> Bool {
        guard let node = bots.states[client].node else { return true }
        switch node {
        case .intermission: return try runIntermission(client)
        case .observer: return try runObserver(client)
        case .respawn: return try runRespawn(client)
        case .stand: return try runStand(client)
        case .seekActivateEntity: return try runSeekActivateEntity(client)
        case .seekNearbyGoal: return try runSeekNearbyGoal(client)
        case .seekLongTermGoal: return try runSeekLongTermGoal(client)
        case .battleFight: return try runBattleFight(client)
        case .battleChase: return try runBattleChase(client)
        case .battleRetreat: return try runBattleRetreat(client)
        case .battleNearbyGoal: return try runBattleNearbyGoal(client)
        }
    }

    /// Clears the log of node switches before a frame (`BotResetNodeSwitches`).
    ///
    /// - Throws: Nothing; the signature matches the other node calls.
    mutating func resetNodeSwitches() throws(EngineError) {
        bots.nodeSwitches.removeAll(keepingCapacity: true)
    }

    /// Prints a bot's node switches when it switched too often in a frame (`BotDumpNodeSwitches`).
    ///
    /// id prints each logged line as a format of its own, then an empty fatal message.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func dumpNodeSwitches(of client: Int) throws(EngineError) {
        let name = try clientName(client, capacity: Self.botNetNameCapacity)
        try botPrint(
            .message, "%s at %1.1f switched more than %d AI nodes\n", .string(name), .float(bots.floatTime),
            .integer(Self.nodeSwitchLimit))
        for line in bots.nodeSwitches { try botPrint(.message, line) }
        try botPrint(.fatal, "")
    }

    /// Logs a switch of a bot's node for `BotDumpNodeSwitches` (`BotRecordNodeSwitch`, `ai_dmnet.c`).
    ///
    /// Each line is formatted into id's 144-byte buffer. id writes past its array of
    /// ``BotAIState/nodeSwitchCapacity`` + 1 lines when a frame switches more often than that; the port keeps
    /// every line.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - node: The node's name.
    ///   - text: Extra text, such as the goal's name.
    ///   - reason: Why the bot switched.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func recordNodeSwitch(_ client: Int, node: String, text: String, reason: String) throws(EngineError) {
        let name = try clientName(client, capacity: Self.botNetNameCapacity)
        let line = formatted(
            capacity: Self.nodeSwitchLineCapacity, "%s at %2.1f entered %s: %s from %s\n", .string(name),
            .float(bots.floatTime), .string(node), .string(text), .string(reason))
        bots.nodeSwitches.append(line)
    }

    /// Logs a switch to one of the seek nodes with the name of the goal on top of the bot's stack
    /// (`AIEnter_Seek_NBG`, `AIEnter_Seek_LTG`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - node: The node's name in the log.
    ///   - reason: Why the bot switched.
    ///   - entering: The node to enter.
    /// - Throws: `EngineError` when the library fails.
    private mutating func enterSeekGoal(_ client: Int, node: String, reason: String, entering: BotNode)
        throws(EngineError)
    {
        if let goal = try topBotGoal(bots.states[client].goalState) {
            let name = try botGoalName(goal.number, capacity: Self.nodeSwitchLineCapacity)
            try recordNodeSwitch(client, node: node, text: name, reason: reason)
        } else {
            try recordNodeSwitch(client, node: node, text: "no goal", reason: reason)
        }
        bots.states[client].node = entering
    }

    /// Returns the place a bot's chat goes, as the bot's `chatto` names it.
    ///
    /// id passes the number on; the library's `BotEnterChat` treats any number but the team's and a tell's as
    /// everyone.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The destination.
    func chatDestination(of client: Int) -> BotChatDestination {
        BotChatDestination(rawValue: bots.states[client].chatTo) ?? .everyone
    }

    /// Sends a bot that is a spectator, at the intermission or dead to the node for that, and returns whether it
    /// went (the first lines of every moving `AINode_*` function).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - observer: The reason logged for a spectator.
    ///   - intermission: The reason logged at the intermission.
    ///   - dead: The reason logged for a dead bot.
    ///   - clearingActivateGoals: Whether to empty the stack of activate goals first, as
    ///     `AINode_Seek_ActivateEntity` does.
    /// - Returns: `true` if the bot switched node; otherwise, `false`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func leaveForBotCondition(
        _ client: Int, observer: String, intermission: String, dead: String, clearingActivateGoals: Bool = false
    ) throws(EngineError) -> Bool {
        if try isBotObserver(client) {
            if clearingActivateGoals { try clearActivateGoalStack(client) }
            try enter(.observer, of: client, reason: observer)
            return true
        }
        if try isAtIntermission(client) {
            if clearingActivateGoals { try clearActivateGoalStack(client) }
            try enter(.intermission, of: client, reason: intermission)
            return true
        }
        if try isBotDead(client) {
            if clearingActivateGoals { try clearActivateGoalStack(client) }
            try enter(.respawn, of: client, reason: dead)
            return true
        }
        return false
    }

    /// Sets the travel a bot's node allows this frame, and returns it (`bs->tfl`).
    ///
    /// Every moving node starts from `TFL_DEFAULT`, adds the grappling hook when `bot_grapple` is on and lava and
    /// slime when the bot is in either, and the seek and battle nodes but retreat and activation add rocket jumps
    /// when the bot can and wants to make them.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - rocketJumps: Whether the node asks `BotCanAndWantsToRocketJump`.
    /// - Returns: The travel flags, `TFL_*` bits.
    /// - Throws: `EngineError` when the library fails.
    @discardableResult
    mutating func setNodeTravelFlags(_ client: Int, rocketJumps: Bool) throws(EngineError) -> Int32 {
        var flags = AASRouteFlags.default
        if bots.variables.grapple.integer != 0 { flags.insert(.grappleHook) }
        if try isInLavaOrSlime(client) { flags.formUnion([.lava, .slime]) }
        if rocketJumps, try canAndWantsToRocketJump(client) { flags.insert(.rocketJump) }
        bots.states[client].travelFlags = flags.rawValue
        return flags.rawValue
    }

    /// Turns a bot's ideal view, now and then, towards a random point it could roam to, half its roll kept.
    ///
    /// id writes these lines out wherever a bot waits or idles: a draw of `random()` against the bot's think
    /// time × 0.8 decides, and only then does `BotRoamGoal` choose the point.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func maybeLookAtRoamGoal(_ client: Int) throws(EngineError) {
        guard random.fraction() < bots.states[client].thinkTime * 0.8 else { return }
        let target = try roamGoal(client)
        lookAlong(client, target - bots.states[client].origin, halvingRoll: true)
    }

    /// Sets a bot's ideal view angles to look along a direction (`vectoangles`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - direction: The direction, of any length.
    ///   - halvingRoll: Whether to halve the roll afterwards, as most of id's callers do.
    mutating func lookAlong(_ client: Int, _ direction: Vector3, halvingRoll: Bool) {
        bots.states[client].idealViewAngles = GameMath.angles(of: direction)
        if halvingRoll { bots.states[client].idealViewAngles.z *= 0.5 }
    }

    /// Returns how much of an entity a bot sees in all directions (`BotEntityVisible` with a 360-degree field).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - entity: The entity's number.
    /// - Returns: `true` if any of it is visible; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func botSees(_ client: Int, entity: Int) throws(EngineError) -> Bool {
        let state = bots.states[client]
        return try entityVisibility(
            viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, fieldOfView: 360, entity: entity) != 0
    }
}
