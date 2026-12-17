// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`AINode_Battle_Fight`, `AINode_Battle_Chase`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Fights a bot's enemy (`AINode_Battle_Fight`).
    ///
    /// The bot switches to a better enemy, seeks its goal a second after its enemy died (chatting about the kill
    /// or a suicide when it wants to), gives up on an invisible enemy that doesn't shoot one time in five, and
    /// chats when it was hurt or hit someone. It chases or seeks when the enemy is out of sight; otherwise it uses
    /// items, chooses a weapon, moves, aims and shoots, and retreats when it wants to unless the fight is
    /// suicidal.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node before moving; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runBattleFight(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "battle fight: observer", intermission: "battle fight: intermission",
            dead: "battle fight: bot dead")
        {
            return false
        }
        _ = try findEnemy(client, current: bots.states[client].enemy)
        guard bots.states[client].enemy >= 0 else {
            try enter(.seekLongTermGoal, of: client, reason: "battle fight: no enemy")
            return false
        }
        let enemy = bots.states[client].enemy
        let information = try botEntityInformation(enemy)
        if bots.states[client].timers.enemyDeath != 0 {
            if bots.states[client].timers.enemyDeath < bots.floatTime - 1.0 {
                bots.states[client].timers.enemyDeath = 0
                if bots.states[client].isEnemySuicide { _ = try chatEnemySuicide(client) }
                if bots.states[client].lastKilledPlayer == enemy, try chatKill(client) {
                    bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
                    try enter(.stand, of: client, reason: "battle fight: enemy dead")
                } else {
                    bots.states[client].timers.longTermGoal = 0
                    try enter(.seekLongTermGoal, of: client, reason: "battle fight: enemy dead")
                }
                return false
            }
        } else if try isEntityDead(information) {
            bots.states[client].timers.enemyDeath = bots.floatTime
        }
        if try isEntityInvisible(information), try !isEntityShooting(information) {
            if random.fraction() < 0.2 {
                try enter(.seekLongTermGoal, of: client, reason: "battle fight: invisible")
                return false
            }
        }
        try noteEnemyPosition(client, information.origin)
        try updateBattleInventory(client, enemy: enemy)
        let state = bots.states[client]
        if state.lastFrameHealth > state.inventory[BotInventory.health] {
            if try chatHitNoDeath(client) {
                bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
                try enter(.stand, of: client, reason: "battle fight: chat health decreased")
                return false
            }
        }
        if state.currentPlayerState.persistent[PersistentStatistic.hits.rawValue] > state.lastHitCount {
            if try chatHitNoKill(client) {
                bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
                try enter(.stand, of: client, reason: "battle fight: chat hit someone")
                return false
            }
        }
        if try !botSees(client, entity: enemy) {
            if try wantsToChase(client) {
                try enter(.battleChase, of: client, reason: "battle fight: enemy out of sight")
            } else {
                try enter(.seekLongTermGoal, of: client, reason: "battle fight: enemy out of sight")
            }
            return false
        }
        try battleUseItems(client)
        let travelFlags = try setNodeTravelFlags(client, rocketJumps: true)
        try chooseWeapon(client)
        var result = try attackMove(client, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.longTermGoal = 0
        }
        try handleBlocking(client, result: &result, activate: false)
        try aimAtEnemy(client)
        try checkAttack(client)
        if !bots.states[client].flags.contains(.fightSuicidal), try wantsToRetreat(client) {
            try enter(.battleRetreat, of: client, reason: "battle fight: wants to retreat")
        }
        return true
    }

    /// Remembers where a bot's enemy is when the point has an area with a way in (`lastenemyorigin`,
    /// `lastenemyareanum`).
    ///
    /// id raises the point 16 units for Team Arena's obelisks; nothing else that a bot fights is moved.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The enemy's origin.
    /// - Throws: `EngineError` when the library fails.
    mutating func noteEnemyPosition(_ client: Int, _ target: Vector3) throws(EngineError) {
        let area = try botPointArea(target)
        guard area != 0, try areaReachability(area) != 0 else { return }
        bots.states[client].lastEnemyOrigin = target
        bots.states[client].lastEnemyArea = area
    }

    /// Chases an enemy the bot lost sight of to where it last saw it (`AINode_Battle_Chase`).
    ///
    /// The bot fights again once it sees that enemy or finds another, and seeks its goal when it has no place
    /// to go, touches it or has chased for ten seconds. Once a second it considers a nearby item within 150
    /// travel units. For two seconds it keeps aiming at the enemy, then looks along its route.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node before moving; otherwise, `true`.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func runBattleChase(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "battle chase: observer", intermission: "battle chase: intermission",
            dead: "battle chase: bot dead")
        {
            return false
        }
        guard bots.states[client].enemy >= 0 else {
            try enter(.seekLongTermGoal, of: client, reason: "battle chase: no enemy")
            return false
        }
        if try botSees(client, entity: bots.states[client].enemy) {
            try enter(.battleFight, of: client, reason: "battle chase")
            return false
        }
        if try findEnemy(client, current: -1) {
            try enter(.battleFight, of: client, reason: "battle chase: better enemy")
            return false
        }
        guard bots.states[client].lastEnemyArea != 0 else {
            try enter(.seekLongTermGoal, of: client, reason: "battle chase: no enemy area")
            return false
        }
        let travelFlags = try setNodeTravelFlags(client, rocketJumps: true)
        try mapScripts(client)
        var goal = BotGoal()
        goal.entity = Int32(bots.states[client].enemy)
        goal.area = bots.states[client].lastEnemyArea
        goal.origin = bots.states[client].lastEnemyOrigin
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        if try isBotTouchingGoal(bots.states[client].origin, goal) { bots.states[client].timers.chase = 0 }
        let chase = bots.states[client].timers.chase
        if chase == 0 || chase < bots.floatTime - 10 {
            try enter(.seekLongTermGoal, of: client, reason: "battle chase: time out")
            return false
        }
        if bots.states[client].timers.check < bots.floatTime {
            bots.states[client].timers.check = bots.floatTime + 1
            let range: Float = 150
            if try nearbyGoal(client, travelFlags: travelFlags, longTermGoal: goal, range: range) {
                bots.states[client].timers.nearbyGoal = bots.floatTime + 0.1 * range + 1
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                try enter(.battleNearbyGoal, of: client, reason: "battle chase: nbg")
                return false
            }
        }
        try updateBattleInventory(client, enemy: bots.states[client].enemy)
        try setUpForMovement(client)
        var result = try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
        if result.isFailure {
            try resetBotAvoidReachabilities(bots.states[client].moveState)
            bots.states[client].timers.longTermGoal = 0
        }
        try handleBlocking(client, result: &result, activate: false)
        if !result.flags.isDisjoint(with: [.movementViewSet, .movementView, .swimView]) {
            bots.states[client].idealViewAngles = result.idealViewAngles
        } else if !bots.states[client].flags.contains(.idealViewSet) {
            if bots.states[client].timers.chase > bots.floatTime - 2 {
                try aimAtEnemy(client)
            } else {
                try lookAlongRoute(client, result: result, goal: goal, travelFlags: travelFlags)
            }
            bots.states[client].idealViewAngles.z *= 0.5
        }
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        if bots.states[client].area == bots.states[client].lastEnemyArea { bots.states[client].timers.chase = 0 }
        if try wantsToRetreat(client) {
            try enter(.battleRetreat, of: client, reason: "battle chase: wants to retreat")
        }
        return true
    }
}
