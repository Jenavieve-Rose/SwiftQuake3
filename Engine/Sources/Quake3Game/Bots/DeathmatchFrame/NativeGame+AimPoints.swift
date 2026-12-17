// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotAimAtEnemy`: leading, ground and corner shots)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns where a bot aims to lead a moving enemy with a projectile weapon, as `BotAimAtEnemy` does.
    ///
    /// An enemy far away and strafing in small steps isn't led. Above 0.8 skill, with its weapon ready, the bot
    /// predicts the enemy's move for the projectile's flight time; above 0.4 it leads along the enemy's
    /// horizontal speed.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - enemy: The enemy's entity information.
    ///   - weapon: The bot's weapon, with a projectile speed.
    ///   - skill: The bot's aim skill for the weapon.
    ///   - best: The point aimed at so far.
    /// - Returns: The led point, or `best`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func ledAimPoint(
        _ client: Int, enemy: AASEntityInfo, weapon: Quake3BotLibrary.WeaponInformation, skill: Float, best: Vector3
    ) throws(EngineError) -> Vector3 {
        let state = bots.states[client]
        let reach = (best - state.origin).length
        let strafe = enemy.origin - state.enemyOrigin
        // Far away and strafing in small steps.
        if reach > 100 && strafe.dot(strafe) < 32 * 32 { return best }
        if skill > 0.8 && state.currentPlayerState.weaponState == WeaponState.ready.rawValue {
            let distance = (enemy.origin - state.origin).length
            let velocity = (enemy.origin - enemy.lastVisibleOrigin) * (1 / enemy.updateInterval)
            var origin = enemy.origin
            origin.z += 1
            let move = try predictClientMovement(
                entity: state.enemy, origin: origin, presence: Self.crouchPresence, isOnGround: false,
                velocity: velocity, commandMove: .zero, commandFrames: 0,
                maximumFrames: Int32(truncating: distance * 10 / weapon.speed), frameTime: 0.1, stopEvents: 0,
                stopArea: 0)
            return move.endPosition
        }
        if skill > 0.4 {
            let distance = (enemy.origin - state.origin).length
            var direction = enemy.origin - enemy.lastVisibleOrigin
            direction.z = 0
            let speed = direction.normalize() / enemy.updateInterval
            return enemy.origin + direction * ((distance / weapon.speed) * speed)
        }
        return best
    }

    /// Returns the ground in front of an enemy when a splash shot can reach it and it sees the enemy, as
    /// `BotAimAtEnemy` checks it; returns `nil` otherwise.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - enemy: The enemy's entity information.
    ///   - best: The point aimed at so far, whose x and y the ground target keeps.
    ///   - start: Where the bot's projectile starts.
    /// - Returns: The ground target, or `nil`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func groundAimPoint(
        _ client: Int, enemy: AASEntityInfo, best: Vector3, start: Vector3
    ) throws(EngineError) -> Vector3? {
        let passing = bots.states[client].entity
        var end = enemy.origin
        end.z -= 64
        let below = try botTrace(
            from: enemy.origin, minimums: .zero, maximums: .zero, to: end, passing: Int(enemy.number),
            mask: Self.shotMask)
        var ground = best
        ground.z = below.startSolid ? enemy.origin.z - 16 : below.endPosition.z - 8
        var trace = try botTrace(
            from: start, minimums: .zero, maximums: .zero, to: ground, passing: passing, mask: Self.shotMask)
        // The hit point is near the ground target, and far enough from the bot.
        guard abs(trace.endPosition.z - ground.z) < 50 else { return nil }
        let miss = trace.endPosition - ground
        guard miss.dot(miss) < 60 * 60 else { return nil }
        let flight = trace.endPosition - start
        guard flight.dot(flight) > 100 * 100 else { return nil }
        // The enemy is visible from the ground target.
        trace.endPosition.z += 1
        let sight = try botTrace(
            from: trace.endPosition, minimums: .zero, maximums: .zero, to: enemy.origin, passing: Int(enemy.number),
            mask: Self.shotMask)
        return sight.fraction >= 1 ? ground : nil
    }

    /// Returns a point around a corner where a hidden enemy will show, when it is more than 80 units from the
    /// bot's eye, as `BotAimAtEnemy` predicts it; returns `nil` otherwise.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Returns: The point, 20 units low, or `nil`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func cornerAimPoint(_ client: Int) throws(EngineError) -> Vector3? {
        let state = bots.states[client]
        // id leaves the goal's other fields as they were on its stack; the port clears them.
        var goal = BotGoal()
        goal.entity = Int32(state.client)
        goal.area = state.area
        goal.origin = state.eye
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        guard
            var target = try predictBotVisiblePosition(
                origin: state.lastEnemyOrigin, area: state.lastEnemyArea, goal: goal,
                travelFlags: AASRouteFlags.default.rawValue)
        else { return nil }
        let toTarget = target - state.eye
        guard toTarget.dot(toTarget) > 80 * 80 else { return nil }
        target.z -= 20
        return target
    }
}
