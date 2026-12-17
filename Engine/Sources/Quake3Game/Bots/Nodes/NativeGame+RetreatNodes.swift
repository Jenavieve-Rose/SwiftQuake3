// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`AINode_Battle_Retreat`, `AINode_Battle_NBG`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Retreats from a bot's enemy towards its long-term goal (`AINode_Battle_Retreat`).
    ///
    /// The bot chases when it wants to, seeks its goal when the enemy died or has been out of sight for four
    /// seconds, and fights another enemy it finds once its own is out of sight. With no way out it fights to the
    /// death. Once a second it considers a nearby item within 150 travel units (50 carrying the flag). A skilled
    /// bot aims at its enemy while it runs; others look along their route. It shoots when it can.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node before moving; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runBattleRetreat(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "battle retreat: observer", intermission: "battle retreat: intermission",
            dead: "battle retreat: bot dead")
        {
            return false
        }
        guard bots.states[client].enemy >= 0 else {
            try enter(.seekLongTermGoal, of: client, reason: "battle retreat: no enemy")
            return false
        }
        let information = try botEntityInformation(bots.states[client].enemy)
        if try isEntityDead(information) {
            try enter(.seekLongTermGoal, of: client, reason: "battle retreat: enemy dead")
            return false
        }
        _ = try findEnemy(client, current: bots.states[client].enemy)
        try setNodeTravelFlags(client, rocketJumps: false)
        try mapScripts(client)
        try updateBattleInventory(client, enemy: bots.states[client].enemy)
        if try wantsToChase(client) {
            try emptyBotGoalStack(bots.states[client].goalState)
            try enter(.battleChase, of: client, reason: "battle retreat: wants to chase")
            return false
        }
        // As id does, the position noted is that of the enemy the bot had before it looked for a better one.
        if try botSees(client, entity: bots.states[client].enemy) {
            bots.states[client].timers.enemyVisible = bots.floatTime
            try noteEnemyPosition(client, information.origin)
        }
        if bots.states[client].timers.enemyVisible < bots.floatTime - 4 {
            try enter(.seekLongTermGoal, of: client, reason: "battle retreat: lost enemy")
            return false
        } else if bots.states[client].timers.enemyVisible < bots.floatTime {
            if try findEnemy(client, current: -1) {
                try enter(.battleFight, of: client, reason: "battle retreat: another enemy")
                return false
            }
        }
        try teamGoals(client, retreat: true)
        try battleUseItems(client)
        guard
            let goal = try currentLongTermGoal(client, travelFlags: bots.states[client].travelFlags, retreat: true)
        else {
            try enterSuicidalFight(client, reason: "battle retreat: no way out")
            return false
        }
        let travelFlags = bots.states[client].travelFlags
        if bots.states[client].timers.check < bots.floatTime {
            bots.states[client].timers.check = bots.floatTime + 1
            var range: Float = 150
            if bots.gameType == GameType.captureTheFlag.rawValue, try isCarryingCTFFlag(client) { range = 50 }
            if try nearbyGoal(client, travelFlags: travelFlags, longTermGoal: goal, range: range) {
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                bots.states[client].timers.nearbyGoal = bots.floatTime + range / 100 + 1
                try enter(.battleNearbyGoal, of: client, reason: "battle retreat: nbg")
                return false
            }
        }
        try setUpForMovement(client)
        var result = try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.longTermGoal = 0
        }
        try handleBlocking(client, result: &result, activate: false)
        try chooseWeapon(client)
        try lookInBattle(client, after: result, goal: goal, travelFlags: travelFlags)
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        try checkAttack(client)
        return true
    }

    /// Goes for a nearby item while fighting (`AINode_Battle_NBG`).
    ///
    /// The bot seeks its nearby goal outside battle when it has no enemy or the enemy died. Once it reached the
    /// item, has none or its time is up it pops it, and retreats towards the goal beneath or fights when none is
    /// left. While moving it aims and shoots as a retreating bot does.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node before moving; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runBattleNearbyGoal(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "battle nbg: observer", intermission: "battle nbg: intermission",
            dead: "battle nbg: bot dead")
        {
            return false
        }
        guard bots.states[client].enemy >= 0 else {
            try enter(.seekNearbyGoal, of: client, reason: "battle nbg: no enemy")
            return false
        }
        let information = try botEntityInformation(bots.states[client].enemy)
        if try isEntityDead(information) {
            try enter(.seekNearbyGoal, of: client, reason: "battle nbg: enemy dead")
            return false
        }
        let travelFlags = try setNodeTravelFlags(client, rocketJumps: true)
        try mapScripts(client)
        if try botSees(client, entity: bots.states[client].enemy) {
            bots.states[client].timers.enemyVisible = bots.floatTime
            try noteEnemyPosition(client, information.origin)
        }
        let goalState = bots.states[client].goalState
        let top = try topBotGoal(goalState)
        if let top {
            if try hasReachedGoal(client, goal: top) { bots.states[client].timers.nearbyGoal = 0 }
        } else {
            bots.states[client].timers.nearbyGoal = 0
        }
        if bots.states[client].timers.nearbyGoal < bots.floatTime {
            try popBotGoal(goalState)
            if try topBotGoal(goalState) != nil {
                try enter(.battleRetreat, of: client, reason: "battle nbg: time out")
            } else {
                try enter(.battleFight, of: client, reason: "battle nbg: time out")
            }
            return false
        }
        let goal = top ?? BotGoal()
        try setUpForMovement(client)
        var result = try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.nearbyGoal = 0
        }
        try handleBlocking(client, result: &result, activate: false)
        try updateBattleInventory(client, enemy: bots.states[client].enemy)
        try chooseWeapon(client)
        try lookInBattle(client, after: result, goal: goal, travelFlags: travelFlags)
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        try checkAttack(client)
        return true
    }

    /// Turns a bot's view while it moves in battle: as the move asks, at the enemy for a bot with more than 0.3
    /// attack skill, or along its route (the view lines of `AINode_Battle_Retreat` and `AINode_Battle_NBG`).
    ///
    /// A move that only set the view (`MOVERESULT_MOVEMENTVIEWSET`) leaves it alone.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - result: The frame's move result.
    ///   - goal: The goal whose route the bot looks along.
    ///   - travelFlags: The travel types (`TFL_*`) of the route.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func lookInBattle(_ client: Int, after result: BotMoveResult, goal: BotGoal, travelFlags: Int32)
        throws(EngineError)
    {
        if !result.flags.isDisjoint(with: [.movementView, .swimView]) {
            bots.states[client].idealViewAngles = result.idealViewAngles
            return
        }
        guard !result.flags.contains(.movementViewSet), !bots.states[client].flags.contains(.idealViewSet) else {
            return
        }
        let skill = try boundedCharacteristicFloat(
            bots.states[client].character, .attackSkill, minimum: 0, maximum: 1)
        if skill > 0.3 {
            try aimAtEnemy(client)
        } else {
            try lookAlongRoute(client, result: result, goal: goal, travelFlags: travelFlags)
            bots.states[client].idealViewAngles.z *= 0.5
        }
    }
}
