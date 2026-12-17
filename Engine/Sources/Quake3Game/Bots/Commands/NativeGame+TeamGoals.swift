// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotGetItemTeamGoal`, `BotGetMessageTeamGoal`, `BotGetPatrolWaypoints`, and the
// lines every `BotMatch_*` order repeats)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Gives a bot an order's long-term goal: who gave it, when it ends, and when the bot next tells its team.
    ///
    /// These are the lines each of `ai_cmd.c`'s and `ai_vcmd.c`'s orders repeats. The bot tells its team what it does
    /// within two seconds, at a time drawn from the game's random numbers.
    ///
    /// ```swift
    /// obeyOrder(client, from: speaker, .getFlag, until: bots.floatTime + BotTimes.getFlag)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - decisionMaker: The client number of the player who gave the order, or -1 when unknown.
    ///   - goal: The order's long-term goal.
    ///   - goalTime: The time the order ends, in seconds of ``BotAIState/floatTime``.
    mutating func obeyOrder(_ client: Int, from decisionMaker: Int, _ goal: LongTermGoal, until goalTime: Float) {
        let now = bots.floatTime
        bots.states[client].team.decisionMaker = decisionMaker
        bots.states[client].team.isOrdered = true
        bots.states[client].team.orderTime = now
        bots.states[client].team.messageTime = now + 2 * random.fraction()
        bots.states[client].team.longTermGoal = goal
        bots.states[client].team.goalTime = goalTime
    }

    /// Returns a goal moved to where the area awareness system last saw a player, or with entity -1 when it knows
    /// no reachable place for the player.
    ///
    /// id writes only the entity, area, origin and an eight-unit box into the bot's goal, so the goal's other
    /// fields stay as they were.
    ///
    /// - Parameters:
    ///   - goal: The goal to change.
    ///   - player: The player's client number.
    /// - Returns: The goal.
    /// - Throws: `EngineError` when a library call fails.
    mutating func teamGoal(_ goal: BotGoal, at player: Int) throws(EngineError) -> BotGoal {
        var goal = goal
        goal.entity = -1
        let information = try botEntityInformation(player)
        guard information.isValid else { return goal }
        let area = try botPointArea(information.origin)
        guard area != 0 else { return goal }
        goal.entity = Int32(player)
        goal.area = area
        goal.origin = information.origin
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        return goal
    }

    /// Looks up the item or checkpoint a chat names as a bot's team goal, and returns whether it was found
    /// (`BotGetMessageTeamGoal` into `bs->teamgoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - name: The item's or checkpoint's name.
    /// - Returns: `true` if the bot has the goal; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func takeMessageTeamGoal(_ client: Int, named name: String) throws(EngineError) -> Bool {
        var goal = bots.states[client].team.goal
        let found = try messageTeamGoal(client, named: name, into: &goal)
        bots.states[client].team.goal = goal
        return found
    }

    /// Finds the item or checkpoint a chat names, and returns whether there is one (`BotGetMessageTeamGoal`).
    ///
    /// An item is any of the level's items with that name that wasn't dropped; a checkpoint is one the bot was told
    /// to remember. As in id, a dropped item that is passed over is still written into `goal`.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - name: The item's or checkpoint's name.
    ///   - goal: The goal to fill.
    /// - Returns: `true` if `goal` is the item or checkpoint; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func messageTeamGoal(_ client: Int, named name: String, into goal: inout BotGoal) throws(EngineError)
        -> Bool
    {
        if try itemTeamGoal(named: name, into: &goal) { return true }
        let checkpoints = bots.states[client].team.checkpoints
        guard let index = try Self.waypointIndex(named: name, in: checkpoints) else { return false }
        goal = checkpoints[index].goal
        return true
    }

    /// Finds the first of the level's items with a name that wasn't dropped, and returns whether there is one
    /// (`BotGetItemTeamGoal`, `ai_cmd.c`).
    ///
    /// The library fills every field of the goal but its item information, which keeps the value `goal` had.
    ///
    /// - Parameters:
    ///   - name: The item's name.
    ///   - goal: The goal to fill.
    /// - Returns: `true` if `goal` is the item; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func itemTeamGoal(named name: String, into goal: inout BotGoal) throws(EngineError) -> Bool {
        guard !name.isEmpty else { return false }
        var index: Int32 = -1
        while let found = try levelItemGoal(after: index, classname: name) {
            let itemInfo = goal.itemInfo
            goal = found.goal
            goal.itemInfo = itemInfo
            index = found.index
            guard index > 0 else { return false }
            // Never defend a dropped item.
            if !goal.flags.contains(.dropped) { return true }
        }
        return false
    }

    /// Reads the key areas a patrol order lists into a bot's patrol points, and returns whether there are at least
    /// two (`BotGetPatrolWaypoints`, `ai_cmd.c`).
    ///
    /// Each key area is an item or checkpoint, and the list ends with "back" (a loop), "reverse" (back the same way)
    /// or nothing (to the end and back). A key area the bot doesn't know ends the order. On failure the bot's old
    /// patrol points are dropped without going back to the pool, as id drops them: see `Reference/DIFFERENCES.md`.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched patrol order.
    /// - Returns: `true` if the bot has the new patrol points; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func takePatrolWaypoints(_ client: Int, _ match: BotMessageMatch) throws(EngineError) -> Bool {
        var keyArea = try matchedText(match, TeamMessage.Variable.keyArea)
        var points: [BotWaypoint] = []
        var flags = PatrolFlags()
        while true {
            guard let area = try findBotMatch(keyArea, contexts: TeamMessage.Context.patrolKeyArea.rawValue) else {
                try botSayTeam(client, "what do you say?")
                dropPatrolWaypoints(client, discarding: points)
                return false
            }
            keyArea = try matchedText(area, TeamMessage.Variable.keyArea)
            var goal = BotGoal()
            guard try messageTeamGoal(client, named: keyArea, into: &goal) else {
                dropPatrolWaypoints(client, discarding: points)
                return false
            }
            guard let waypoint = try createWaypoint(named: keyArea, origin: goal.origin, area: goal.area) else { break }
            points.append(waypoint)
            let subtype = TeamMessage.Subtype(rawValue: area.subtype)
            if subtype.contains(.back) {
                flags = .loop
                break
            } else if subtype.contains(.reverse) {
                flags = .reverse
                break
            } else if subtype.contains(.more) {
                keyArea = try matchedText(area, TeamMessage.Variable.more)
            } else {
                break
            }
        }
        guard points.count >= 2 else {
            try botSayTeam(client, "I need more key points to patrol\n")
            bots.waypoints.giveBack(points.count)
            return false
        }
        bots.waypoints.giveBack(bots.states[client].team.patrolPoints.count)
        bots.states[client].team.patrolPoints = points
        bots.states[client].team.currentPatrolPoint = 0
        bots.states[client].team.patrolFlags = flags
        return true
    }

    /// Gives the waypoints of an unfinished patrol order back to the pool and forgets the bot's patrol points
    /// without giving them back (`BotFreeWaypoints(newpatrolpoints); bs->patrolpoints = NULL`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - points: The new order's waypoints so far.
    private mutating func dropPatrolWaypoints(_ client: Int, discarding points: [BotWaypoint]) {
        bots.waypoints.giveBack(points.count)
        bots.states[client].team.patrolPoints = []
        bots.states[client].team.currentPatrolPoint = nil
    }
}
