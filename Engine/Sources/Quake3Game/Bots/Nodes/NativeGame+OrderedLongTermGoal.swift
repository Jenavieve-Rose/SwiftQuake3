// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotGetLongTermGoal`: `LTG_DEFENDKEYAREA`, `LTG_KILL`, `LTG_GETITEM`, `LTG_CAMP`,
// `LTG_CAMPORDER`, `LTG_PATROL` and the `GT_CTF` goals)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Returns the goal of a bot defending a key area (`LTG_DEFENDKEYAREA`).
    ///
    /// Within 70 units of the area the bot wanders off for three to six seconds, as far as 100 travel units
    /// with a persistent power-up and a good weapon and 350 without.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The area's goal.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func defendKeyAreaGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        if isTeamMessageDue(client) {
            let name = try botGoalName(bots.states[client].team.goal.number, capacity: Self.botMessageCapacity)
            try sayTeamTask(
                client, "defend_start", variables: [name], to: 0, destination: .team, voiceChat: "ondefense")
            bots.states[client].team.messageTime = 0
        }
        let goal = bots.states[client].team.goal
        if bots.states[client].team.goalTime < bots.floatTime {
            let name = try botGoalName(bots.states[client].team.goal.number, capacity: Self.botMessageCapacity)
            try sayTeamTask(client, "defend_stop", variables: [name], to: 0, destination: .team)
            bots.states[client].team.longTermGoal = nil
        }
        let direction = goal.origin - bots.states[client].origin
        if direction.dot(direction) < 70 * 70 {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.defendAway = bots.floatTime + 3 + 3 * random.fraction()
            bots.states[client].timers.defendAwayRange = try hasPersistentPowerupAndWeapon(client) ? 100 : 350
        }
        return goal
    }

    /// Returns the goal of a bot ordered to kill someone (`LTG_KILL`): items, until the kill or the time is up.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    /// - Returns: The item goal, or `nil` for none.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func killGoal(_ client: Int, travelFlags: Int32) throws(EngineError) -> BotGoal? {
        let victim = Int(bots.states[client].team.goal.entity)
        let maker = bots.states[client].team.decisionMaker
        if isTeamMessageDue(client) {
            let name = try easyClientName(victim, capacity: Self.botMessageCapacity)
            try sayTeamTask(client, "kill_start", variables: [name], to: maker, destination: .tell)
            bots.states[client].team.messageTime = 0
        }
        if bots.states[client].lastKilledPlayer == victim {
            let name = try easyClientName(victim, capacity: Self.botMessageCapacity)
            try sayTeamTask(client, "kill_done", variables: [name], to: maker, destination: .tell)
            bots.states[client].lastKilledPlayer = -1
            bots.states[client].team.longTermGoal = nil
        }
        if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
        return try itemLongTermGoal(client, travelFlags: travelFlags)
    }

    /// Returns the goal of a bot ordered to get an item (`LTG_GETITEM`), until it has it, sees it is gone or
    /// its time is up.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The item's goal.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func getItemGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let maker = bots.states[client].team.decisionMaker
        if isTeamMessageDue(client) {
            let name = try botGoalName(bots.states[client].team.goal.number, capacity: Self.botMessageCapacity)
            try sayTeamTask(
                client, "getitem_start", variables: [name], to: maker, destination: .tell, voiceChat: "yes",
                voiceTarget: maker, affirmative: true)
            bots.states[client].team.messageTime = 0
        }
        let goal = bots.states[client].team.goal
        if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
        let state = bots.states[client]
        if try isBotItemGoalHidden(viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, goal: goal) {
            let name = try botGoalName(state.team.goal.number, capacity: Self.botMessageCapacity)
            try sayTeamTask(client, "getitem_notthere", variables: [name], to: maker, destination: .tell)
            bots.states[client].team.longTermGoal = nil
        } else if try hasReachedGoal(client, goal: goal) {
            let name = try botGoalName(bots.states[client].team.goal.number, capacity: Self.botMessageCapacity)
            try sayTeamTask(client, "getitem_gotit", variables: [name], to: maker, destination: .tell)
            bots.states[client].team.longTermGoal = nil
        }
        return goal
    }

    /// Returns the goal of a camping bot (`LTG_CAMP`, `LTG_CAMPORDER`).
    ///
    /// Within 60 units of its spot the bot stays: it looks around, crouches now and then, and gives up in
    /// water, slime or lava. Only a bot ordered to camp talks about it.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The spot's goal, or `nil` to stay where it is.
    /// - Throws: `EngineError` when the engine, the library or another part of the bot AI fails.
    mutating func campGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let maker = bots.states[client].team.decisionMaker
        if isTeamMessageDue(client) {
            if bots.states[client].team.longTermGoal == .campOrder {
                let name = try easyClientName(bots.states[client].team.teammate, capacity: Self.botNetNameCapacity)
                try sayTeamTask(
                    client, "camp_start", variables: [name], to: maker, destination: .tell, voiceChat: "yes",
                    voiceTarget: maker, affirmative: true)
            }
            bots.states[client].team.messageTime = 0
        }
        let goal = bots.states[client].team.goal
        if bots.states[client].team.goalTime < bots.floatTime {
            if bots.states[client].team.longTermGoal == .campOrder {
                try sayTeamTask(client, "camp_stop", variables: [], to: maker, destination: .tell)
            }
            bots.states[client].team.longTermGoal = nil
        }
        let direction = goal.origin - bots.states[client].origin
        guard direction.dot(direction) < 60 * 60 else { return goal }
        if bots.states[client].timers.arrive == 0 {
            if bots.states[client].team.longTermGoal == .campOrder {
                let name = try easyClientName(bots.states[client].team.teammate, capacity: Self.botNetNameCapacity)
                try sayTeamTask(
                    client, "camp_arrive", variables: [name], to: maker, destination: .tell,
                    voiceChat: "inposition", voiceTarget: maker)
            }
            bots.states[client].timers.arrive = bots.floatTime
        }
        try maybeLookAtRoamGoal(client)
        try maybeCrouch(client)
        if bots.states[client].timers.attackCrouch > bots.floatTime { try botCrouch(client) }
        if try isSwimming(at: bots.states[client].origin) {
            bots.states[client].timers.attackCrouch = bots.floatTime - 1
        }
        let state = bots.states[client]
        let contents = try services.contents(at: state.eye, passing: Int32(state.entity), in: &self)
        if !contents.isDisjoint(with: Self.breathlessContents) {
            if bots.states[client].team.longTermGoal == .campOrder {
                try sayTeamTask(client, "camp_stop", variables: [], to: maker, destination: .tell)
                if bots.states[client].team.lastGoalLongTermGoal == .campOrder {
                    bots.states[client].team.lastGoalLongTermGoal = nil
                }
            }
            bots.states[client].team.longTermGoal = nil
        }
        try resetBotAvoidReachabilities(bots.states[client].moveState)
        return nil
    }

    /// Returns the goal of a patrolling bot (`LTG_PATROL`): its next patrol point.
    ///
    /// Touching a point moves the bot on to the next one in its direction; at either end of the list it turns
    /// round (`PATROL_BACK`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The point's goal, or `nil` when the bot has no point.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func patrolGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let maker = bots.states[client].team.decisionMaker
        if isTeamMessageDue(client) {
            let route = bots.states[client].team.patrolPoints.map(\.name).joined(separator: " to ")
            try sayTeamTask(
                client, "patrol_start", variables: [route], to: maker, destination: .tell, voiceChat: "yes",
                voiceTarget: maker, affirmative: true)
            bots.states[client].team.messageTime = 0
        }
        guard let current = bots.states[client].team.currentPatrolPoint else {
            bots.states[client].team.longTermGoal = nil
            return nil
        }
        let points = bots.states[client].team.patrolPoints
        if try isBotTouchingGoal(bots.states[client].origin, points[current].goal) {
            let step = Self.patrolStep(from: current, count: points.count, flags: bots.states[client].team.patrolFlags)
            bots.states[client].team.currentPatrolPoint = step.point
            bots.states[client].team.patrolFlags = step.flags
        }
        if bots.states[client].team.goalTime < bots.floatTime {
            try sayTeamTask(client, "patrol_stop", variables: [], to: maker, destination: .tell)
            bots.states[client].team.longTermGoal = nil
        }
        guard let point = bots.states[client].team.currentPatrolPoint else {
            bots.states[client].team.longTermGoal = nil
            return nil
        }
        return points[point].goal
    }

    /// Returns the flag goal of a bot in capture the flag, if its task is one (the `GT_CTF` goals of
    /// `BotGetLongTermGoal`).
    ///
    /// Getting the enemy's flag notes it taken once touched; rushing to base with the flag waits five to fifteen
    /// seconds on touching it; returning the team's flag goes to the enemy's base. Each takes an alternative
    /// route when it has one.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether a flag task decided the goal, and the goal (`nil` for none).
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func captureTheFlagGoal(_ client: Int) throws(EngineError) -> (isHandled: Bool, goal: BotGoal?) {
        let kind = bots.states[client].team.longTermGoal
        if kind == .getFlag {
            if isTeamMessageDue(client) {
                try sayTeamTask(
                    client, "captureflag_start", variables: [], to: 0, destination: .team, voiceChat: "ongetflag")
                bots.states[client].team.messageTime = 0
            }
            guard var goal = try flagGoal(client, own: false) else { return (true, nil) }
            if try isBotTouchingGoal(bots.states[client].origin, goal) {
                switch try botTeam(client) {
                case .red: bots.states[client].team.blueFlagStatus = 1
                case .blue: bots.states[client].team.redFlagStatus = 1
                default: break
                }
                bots.states[client].team.longTermGoal = nil
            }
            if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
            goal = try alternateRoute(client, goal: goal)
            return (true, goal)
        }
        if kind == .rushBase, bots.states[client].timers.rushBaseAway < bots.floatTime {
            guard var goal = try flagGoal(client, own: true) else { return (true, nil) }
            if try !isCarryingCTFFlag(client) { bots.states[client].team.longTermGoal = nil }
            if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
            if try isBotTouchingGoal(bots.states[client].origin, goal) {
                if try isCarryingCTFFlag(client) {
                    try resetBotAvoidReachabilities(bots.states[client].moveState)
                    bots.states[client].timers.rushBaseAway = bots.floatTime + 5 + 10 * random.fraction()
                } else {
                    bots.states[client].team.longTermGoal = nil
                }
            }
            goal = try alternateRoute(client, goal: goal)
            return (true, goal)
        }
        if kind == .returnFlag {
            if isTeamMessageDue(client) {
                try sayTeamTask(
                    client, "returnflag_start", variables: [], to: 0, destination: .team,
                    voiceChat: "onreturnflag")
                bots.states[client].team.messageTime = 0
            }
            guard var goal = try flagGoal(client, own: false) else { return (true, nil) }
            if try isBotTouchingGoal(bots.states[client].origin, goal) {
                bots.states[client].team.longTermGoal = nil
            }
            if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
            goal = try alternateRoute(client, goal: goal)
            return (true, goal)
        }
        return (false, nil)
    }

    /// Returns the goal of a flag by the bot's team, or ends its task when it has no team (the `switch
    /// (BotTeam(bs))` of the flag goals).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - own: Whether to return the bot's own team's flag; otherwise the enemy's.
    /// - Returns: The flag's goal, or `nil` for a bot on neither team.
    /// - Throws: `EngineError` when another part of the bot AI fails.
    private mutating func flagGoal(_ client: Int, own: Bool) throws(EngineError) -> BotGoal? {
        switch try botTeam(client) {
        case .red: return own ? bots.redFlag : bots.blueFlag
        case .blue: return own ? bots.blueFlag : bots.redFlag
        default:
            bots.states[client].team.longTermGoal = nil
            return nil
        }
    }
}
