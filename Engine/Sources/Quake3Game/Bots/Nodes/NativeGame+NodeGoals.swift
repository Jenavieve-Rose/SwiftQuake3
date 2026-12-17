// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotGetAirGoal`, `BotGoForAir`, `BotNearbyGoal`, `BotReachedGoal`,
// `BotGetItemLongTermGoal`, `BotLongTermGoal`, `LOOKAHEAD_DISTANCE`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The contents a bot can't breathe in (`CONTENTS_WATER|CONTENTS_SLIME|CONTENTS_LAVA`).
    static let breathlessContents: ContentFlags = [.water, .slime, .lava]

    /// How far along its route a moving bot looks for a point to face, in units (`LOOKAHEAD_DISTANCE`).
    static let lookAheadDistance: Float = 300

    /// Returns a point above a swimming bot where it can breathe (`BotGetAirGoal`, `ai_dmnet.c`).
    ///
    /// id traces a flat box up until it hits something solid, then back down until it meets water, slime or
    /// lava; the goal is just below that surface, in its area.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The goal, or `nil` when the trace never reaches the surface or the point has no area.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func airGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let state = bots.states[client]
        let minimums = Vector3(-15, -15, -2)
        let maximums = Vector3(15, 15, 2)
        var end = state.origin
        end.z += 1000
        let solid = ContentFlags([.solid, .playerClip])
        var trace = try botTrace(
            from: state.origin, minimums: minimums, maximums: maximums, to: end, passing: state.entity,
            mask: Int32(bitPattern: solid.rawValue))
        end = trace.endPosition
        trace = try botTrace(
            from: end, minimums: minimums, maximums: maximums, to: state.origin, passing: state.entity,
            mask: Int32(bitPattern: Self.breathlessContents.rawValue))
        guard trace.fraction > 0 else { return nil }
        let area = try botPointArea(trace.endPosition)
        guard area != 0 else { return nil }
        var goal = BotGoal()
        goal.origin = trace.endPosition
        goal.origin.z -= 2
        goal.area = area
        goal.mins = Vector3(-15, -15, -1)
        goal.maxs = Vector3(15, 15, 1)
        goal.flags = .air
        return goal
    }

    /// Sends a bot that is out of air to air, or to a nearby item that gets it there (`BotGoForAir`, `ai_dmnet.c`).
    ///
    /// A bot needs air six seconds after it last had some. Without a way up it tries nearby items in turn,
    /// popping each one that is under water, and resets its avoided goals when none is left.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    ///   - longTermGoal: The bot's long-term goal, if any.
    ///   - range: How far the bot may go, in travel time.
    /// - Returns: `true` if the bot pushed a goal that gets it air; otherwise, `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func goForAir(_ client: Int, travelFlags: Int32, longTermGoal: BotGoal?, range: Float) throws(EngineError)
        -> Bool
    {
        guard bots.states[client].timers.lastAir < bots.floatTime - 6 else { return false }
        let goalState = bots.states[client].goalState
        if let goal = try airGoal(client) {
            try pushBotGoal(goalState, goal)
            return true
        }
        while try chooseBotNearbyGoalItem(
            goalState, origin: bots.states[client].origin, inventory: bots.states[client].inventory,
            travelFlags: travelFlags, longTermGoal: longTermGoal, maximumTime: range)
        {
            let goal = try topBotGoal(goalState) ?? BotGoal()
            let contents = try navigationPointContents(goal.origin)
            if contents & Int32(bitPattern: Self.breathlessContents.rawValue) == 0 { return true }
            try popBotGoal(goalState)
        }
        try resetBotAvoidGoals(goalState)
        return false
    }

    /// Chooses a nearby item for a bot and pushes it as its goal (`BotNearbyGoal`, `ai_dmnet.c`).
    ///
    /// Air comes first. A bot carrying the enemy's flag less than three seconds from its base only takes items
    /// within 50 travel units.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    ///   - longTermGoal: The bot's long-term goal, if any.
    ///   - range: How far the bot may go, in travel time.
    /// - Returns: `true` if the bot has a nearby goal; otherwise, `false`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func nearbyGoal(_ client: Int, travelFlags: Int32, longTermGoal: BotGoal?, range: Float)
        throws(EngineError) -> Bool
    {
        if try goForAir(client, travelFlags: travelFlags, longTermGoal: longTermGoal, range: range) { return true }
        var range = range
        if try isCarryingCTFFlag(client) {
            let state = bots.states[client]
            let time = try areaTravelTime(
                from: state.area, origin: state.origin, to: state.team.goal.area,
                travelFlags: AASRouteFlags.default.rawValue)
            if time < 300 { range = 50 }
        }
        let state = bots.states[client]
        return try chooseBotNearbyGoalItem(
            state.goalState, origin: state.origin, inventory: state.inventory, travelFlags: travelFlags,
            longTermGoal: longTermGoal, maximumTime: range)
    }

    /// Returns `true` if a bot has reached a goal, by the goal's kind (`BotReachedGoal`, `ai_dmnet.c`); otherwise,
    /// `false`.
    ///
    /// An item is reached when the bot touches it (which avoids it from then on unless it was dropped), when the
    /// bot should see it but doesn't, or when the bot stands over or under it in its area without swimming. Air is
    /// reached by touching it or by having breathed in the last second; anything else by touching it.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - goal: The goal.
    /// - Returns: Whether the goal is reached.
    /// - Throws: `EngineError` when the library fails.
    mutating func hasReachedGoal(_ client: Int, goal: BotGoal) throws(EngineError) -> Bool {
        let state = bots.states[client]
        if goal.flags.contains(.item) {
            if try isBotTouchingGoal(state.origin, goal) {
                if !goal.flags.contains(.dropped) {
                    try setBotAvoidGoalTime(state.goalState, number: goal.number, time: -1)
                }
                return true
            }
            if try isBotItemGoalHidden(viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, goal: goal) {
                return true
            }
            if state.area == goal.area, state.origin.x > goal.origin.x + goal.mins.x,
                state.origin.x < goal.origin.x + goal.maxs.x, state.origin.y > goal.origin.y + goal.mins.y,
                state.origin.y < goal.origin.y + goal.maxs.y
            {
                if try !isSwimming(at: state.origin) { return true }
            }
        } else if goal.flags.contains(.air) {
            if try isBotTouchingGoal(state.origin, goal) { return true }
            if state.timers.lastAir > bots.floatTime - 1 { return true }
        } else {
            if try isBotTouchingGoal(state.origin, goal) { return true }
        }
        return false
    }

    /// Returns the item a bot goes for when it has no team goal, choosing a new one when needed
    /// (`BotGetItemLongTermGoal`, `ai_dmnet.c`).
    ///
    /// A bot keeps an item for 20 seconds. It chooses again when its stack is empty, when it reached the item
    /// (then it also chooses a weapon) or when the time is up; if nothing can be chosen it forgets every goal and
    /// reachability it avoids.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    /// - Returns: The goal on top of the bot's stack, or `nil` for none.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func itemLongTermGoal(_ client: Int, travelFlags: Int32) throws(EngineError) -> BotGoal? {
        let goalState = bots.states[client].goalState
        let goal = try topBotGoal(goalState)
        if let goal {
            if try hasReachedGoal(client, goal: goal) {
                try chooseWeapon(client)
                bots.states[client].timers.longTermGoal = 0
            }
        } else {
            bots.states[client].timers.longTermGoal = 0
        }
        guard bots.states[client].timers.longTermGoal < bots.floatTime else { return goal }
        try popBotGoal(goalState)
        let state = bots.states[client]
        if try chooseBotLongTermGoalItem(
            goalState, origin: state.origin, inventory: state.inventory, travelFlags: travelFlags)
        {
            bots.states[client].timers.longTermGoal = bots.floatTime + 20
        } else {
            try resetBotAvoidGoals(goalState)
            try resetBotAvoidReachabilities(state.moveState)
        }
        return try topBotGoal(goalState)
    }

    /// Returns a bot's long-term goal, or the team mate it leads while it does (`BotLongTermGoal`, `ai_dmnet.c`).
    ///
    /// A leading bot heads for the team mate it leads; it backs up for two seconds when it lost sight of them
    /// for a second, waits looking at them when they fall more than 500 units behind, and asks them every 20
    /// seconds to follow. As id does, its chats go to ``BotTeamState/teammate``, not to the one it leads.
    /// Otherwise the goal is ``longTermGoal(_:travelFlags:retreat:)``'s.
    ///
    /// ```swift
    /// guard let goal = try currentLongTermGoal(client, travelFlags: flags, retreat: false) else { return true }
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    ///   - retreat: Whether the bot is retreating.
    /// - Returns: The goal, or `nil` when the bot should stay where it is.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func currentLongTermGoal(_ client: Int, travelFlags: Int32, retreat: Bool) throws(EngineError) -> BotGoal?
    {
        guard bots.states[client].team.leadTime > 0, !retreat else {
            return try longTermGoal(client, travelFlags: travelFlags, retreat: retreat)
        }
        let leadTeammate = bots.states[client].team.leadTeammate
        if bots.states[client].team.leadTime < bots.floatTime {
            try tellTeammate(client, "lead_stop", naming: leadTeammate)
            bots.states[client].team.leadTime = 0
            return try longTermGoal(client, travelFlags: travelFlags, retreat: retreat)
        }
        let messageTime = bots.states[client].team.leadMessageTime
        if messageTime < 0, -messageTime < bots.floatTime {
            try tellTeammate(client, "followme", naming: leadTeammate)
            bots.states[client].team.leadMessageTime = bots.floatTime
        }
        let information = try botEntityInformation(leadTeammate)
        if information.isValid {
            let area = try botPointArea(information.origin)
            if area != 0, try areaReachability(area) != 0 {
                bots.states[client].team.leadGoal = bots.states[client].team.leadGoal.following(
                    entity: leadTeammate, area: area, origin: information.origin)
            }
        }
        if try botSees(client, entity: leadTeammate) { bots.states[client].team.leadVisibleTime = bots.floatTime }
        if bots.states[client].team.leadVisibleTime < bots.floatTime - 1 {
            bots.states[client].team.leadBackupTime = bots.floatTime + 2
        }
        let away = bots.states[client].origin - bots.states[client].team.leadGoal.origin
        let squaredDistance = away.dot(away)
        if bots.states[client].team.leadBackupTime > bots.floatTime {
            if bots.states[client].team.leadMessageTime < bots.floatTime - 20 {
                try tellTeammate(client, "followme", naming: leadTeammate)
                bots.states[client].team.leadMessageTime = bots.floatTime
            }
            if squaredDistance < 100 * 100 { bots.states[client].team.leadBackupTime = 0 }
            return bots.states[client].team.leadGoal
        }
        if squaredDistance > 500 * 500 {
            if bots.states[client].team.leadMessageTime < bots.floatTime - 20 {
                try tellTeammate(client, "followme", naming: leadTeammate)
                bots.states[client].team.leadMessageTime = bots.floatTime
            }
            lookAlong(client, information.origin - bots.states[client].origin, halvingRoll: true)
            return nil
        }
        return try longTermGoal(client, travelFlags: travelFlags, retreat: retreat)
    }

    /// Tells a bot's team mate a chat that names a player (the `lead_stop` and `followme` chats of
    /// `BotLongTermGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - type: The chat's type.
    ///   - player: The player the chat names, by the easy form of their name.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func tellTeammate(_ client: Int, _ type: String, naming player: Int) throws(EngineError) {
        let name = try easyClientName(player, capacity: Self.botMessageCapacity)
        try botInitialChat(client, type: type, variables: [name])
        try enterBotChat(bots.states[client].chatState, client: bots.states[client].team.teammate, to: .tell)
    }
}

extension BotGoal {
    /// Returns the goal moved onto a followed player: their entity, area and origin, and a box 8 units each way
    /// (the team goals of `BotGetLongTermGoal` and `BotLongTermGoal`).
    ///
    /// id updates the goal in place, so its number, flags and item stay as they were.
    ///
    /// ```swift
    /// state.team.goal = state.team.goal.following(entity: mate, area: area, origin: information.origin)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The player's entity number.
    ///   - area: The player's area.
    ///   - origin: The player's origin.
    /// - Returns: The changed goal.
    func following(entity: Int, area: Int32, origin: Vector3) -> BotGoal {
        var goal = self
        goal.entity = Int32(entity)
        goal.area = area
        goal.origin = origin
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        return goal
    }
}
