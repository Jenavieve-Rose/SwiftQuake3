// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`AINode_Seek_NBG`, `AINode_Seek_LTG`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Goes for the nearby item on top of a bot's goal stack (`AINode_Seek_NBG`).
    ///
    /// The bot returns to its long-term goal once it reached the item (choosing a weapon), has none, or its
    /// time is up. While moving it looks along the route to the goal beneath the item, and a bot that finds an
    /// enemy fights or, wanting to retreat, keeps its item as a battle goal.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runSeekNearbyGoal(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "seek nbg: observer", intermission: "seek nbg: intermision", dead: "seek nbg: bot dead")
        {
            return false
        }
        let travelFlags = try setNodeTravelFlags(client, rocketJumps: true)
        try mapScripts(client)
        bots.states[client].enemy = -1
        let goalState = bots.states[client].goalState
        var goal = try topBotGoal(goalState)
        if let top = goal {
            if try hasReachedGoal(client, goal: top) {
                try chooseWeapon(client)
                bots.states[client].timers.nearbyGoal = 0
            }
        } else {
            bots.states[client].timers.nearbyGoal = 0
        }
        if bots.states[client].timers.nearbyGoal < bots.floatTime {
            try popBotGoal(goalState)
            bots.states[client].timers.check = bots.floatTime + 0.05
            try enter(.seekLongTermGoal, of: client, reason: "seek nbg: time out")
            return false
        }
        let target = goal ?? BotGoal()
        if try predictObstacles(client, goal: target) { return false }
        try setUpForMovement(client)
        var result = try moveBotToGoal(bots.states[client].moveState, target, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.nearbyGoal = 0
        }
        try handleBlocking(client, result: &result, activate: true)
        try clearPath(client, result: &result)
        if result.flags.isDisjoint(with: [.movementViewSet, .movementView, .swimView, .waiting]),
            !bots.states[client].flags.contains(.idealViewSet)
        {
            // id looks along the route to the goal under the item, or the item itself when it is alone.
            if let second = try secondBotGoal(goalState) {
                goal = second
            } else if let top = try topBotGoal(goalState) {
                goal = top
            }
        }
        try look(client, after: result, at: goal ?? target, travelFlags: travelFlags)
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        if try findEnemy(client, current: -1) {
            if try wantsToRetreat(client) {
                try enter(.battleNearbyGoal, of: client, reason: "seek nbg: found enemy")
            } else {
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                try emptyBotGoalStack(goalState)
                try enter(.battleFight, of: client, reason: "seek nbg: found enemy")
            }
        }
        return true
    }

    /// Goes for a bot's long-term goal (`AINode_Seek_LTG`).
    ///
    /// The bot may stop to chat at random, gestures after a kill, fights or retreats from an enemy it finds, and
    /// updates its team goals. Twice a second it considers camping and a nearby item within 150 travel units
    /// (400 while defending, 50 carrying the flag). While moving it looks along its route, around while it waits,
    /// or around at random when it isn't moving.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runSeekLongTermGoal(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "seek ltg: observer", intermission: "seek ltg: intermission", dead: "seek ltg: bot dead")
        {
            return false
        }
        if try chatRandom(client) {
            bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
            try enter(.stand, of: client, reason: "seek ltg: random chat")
            return false
        }
        try setNodeTravelFlags(client, rocketJumps: true)
        try mapScripts(client)
        bots.states[client].enemy = -1
        if bots.states[client].timers.killedEnemy > bots.floatTime - 2 {
            if random.fraction() < bots.states[client].thinkTime * 1 { try botGesture(client) }
        }
        if try findEnemy(client, current: -1) {
            if try wantsToRetreat(client) {
                try enter(.battleRetreat, of: client, reason: "seek ltg: found enemy")
            } else {
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                try emptyBotGoalStack(bots.states[client].goalState)
                try enter(.battleFight, of: client, reason: "seek ltg: found enemy")
            }
            return false
        }
        try teamGoals(client, retreat: false)
        guard
            let goal = try currentLongTermGoal(
                client, travelFlags: bots.states[client].travelFlags, retreat: false)
        else { return true }
        if bots.states[client].timers.check < bots.floatTime {
            bots.states[client].timers.check = bots.floatTime + 0.5
            _ = try wantsToCamp(client)
            var range: Int32 = bots.states[client].team.longTermGoal == .defendKeyArea ? 400 : 150
            if bots.gameType == GameType.captureTheFlag.rawValue, try isCarryingCTFFlag(client) { range = 50 }
            if try nearbyGoal(
                client, travelFlags: bots.states[client].travelFlags, longTermGoal: goal, range: Float(range))
            {
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                bots.states[client].timers.nearbyGoal = bots.floatTime + 4 + Float(range) * 0.01
                try enter(.seekNearbyGoal, of: client, reason: "ltg seek: nbg")
                return false
            }
        }
        if try predictObstacles(client, goal: goal) { return false }
        try setUpForMovement(client)
        let travelFlags = bots.states[client].travelFlags
        var result = try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.longTermGoal = 0
        }
        try handleBlocking(client, result: &result, activate: true)
        try clearPath(client, result: &result)
        if !result.flags.isDisjoint(with: [.movementViewSet, .movementView, .swimView]) {
            bots.states[client].idealViewAngles = result.idealViewAngles
        } else if result.flags.contains(.waiting) {
            try maybeLookAtRoamGoal(client)
        } else if !bots.states[client].flags.contains(.idealViewSet) {
            if let target = try botMovementViewTarget(
                bots.states[client].moveState, goal: goal, travelFlags: travelFlags,
                lookAhead: Self.lookAheadDistance)
            {
                lookAlong(client, target - bots.states[client].origin, halvingRoll: false)
            } else if result.movementDirection.dot(result.movementDirection) != 0 {
                lookAlong(client, result.movementDirection, halvingRoll: false)
            } else {
                try maybeLookAtRoamGoal(client)
            }
            bots.states[client].idealViewAngles.z *= 0.5
        }
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        return true
    }
}
