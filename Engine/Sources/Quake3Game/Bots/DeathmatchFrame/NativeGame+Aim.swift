// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotAimAtEnemy`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Turns a bot's ideal view towards its enemy, leading and missing it as its skill and accuracy say
    /// (`BotAimAtEnemy`).
    ///
    /// An enemy that isn't a player is aimed at directly. Against a player the bot waits for its reaction time
    /// when its skill is above 0.95, takes the accuracy and skill of its weapon, and aims worse at an invisible
    /// enemy or one that changed direction. A visible enemy is led for a projectile weapon, exactly with a
    /// predicted move above 0.8 skill or along its speed above 0.4, and splash weapons aim at the ground in front
    /// of it above 0.6. An enemy out of sight is aimed at where it was last seen, or around a corner with a
    /// splash weapon. The view then wanders with the weapon's spread and the missing accuracy; with
    /// `bot_challenge` on, a very accurate bot sets its view straight away.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func aimAtEnemy(_ client: Int) throws(EngineError) {
        let enemy = bots.states[client].enemy
        if enemy < 0 { return }
        var information = try botEntityInformation(enemy)
        // Not a player: an obelisk, aimed at directly.
        if enemy >= Self.clientLimit {
            let target = information.origin
            bots.states[client].idealViewAngles = GameMath.angles(of: target - bots.states[client].eye)
            bots.states[client].aimTarget = target
            return
        }
        let now = bots.floatTime
        let character = bots.states[client].character
        var skill = try boundedCharacteristicFloat(character, .aimSkill, minimum: 0, maximum: 1)
        var accuracy = try boundedCharacteristicFloat(character, .aimAccuracy, minimum: 0, maximum: 1)
        if skill > 0.95 {
            // Don't aim too early.
            let reaction = try boundedCharacteristicFloat(character, .reactionTime, minimum: 0, maximum: 1)
            let reactionTime = 0.5 * reaction
            if bots.states[client].timers.enemySight > now - reactionTime { return }
            if bots.states[client].timers.teleport > now - reactionTime { return }
        }
        let weapon = try botWeaponInformation(bots.states[client].weaponState, weapon: bots.states[client].weapon)
        try applyWeaponAim(character, weapon: weapon.number, skill: &skill, accuracy: &accuracy)
        if accuracy <= 0 { accuracy = 0.0001 }
        information = try botEntityInformation(enemy)
        // Against an invisible enemy, the bot mostly shoots badly.
        if try isEntityInvisible(information), random.fraction() > 0.1 { accuracy *= 0.4 }
        let enemyVelocity = (information.origin - information.lastVisibleOrigin) * (1 / information.updateInterval)
        // The enemy's origin and velocity are remembered every half second.
        if bots.states[client].timers.enemyPosition < now {
            bots.states[client].timers.enemyPosition = now + 0.5
            bots.states[client].enemyVelocity = enemyVelocity
            bots.states[client].enemyOrigin = information.origin
        }
        if skill < 0.9 {
            let moved = information.origin - bots.states[client].enemyOrigin
            // The enemy moved a bit and changed direction.
            if moved.dot(moved) > 48 * 48, bots.states[client].enemyVelocity.dot(enemyVelocity) < 0 {
                accuracy *= 0.7
            }
        }
        let state = bots.states[client]
        let visibility = try entityVisibility(
            viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, fieldOfView: 360, entity: enemy)
        // id keeps the visibility in an `int`, so fog that dims an enemy at all hides it here.
        let isVisible = Int32(visibility) != 0
        var best: Vector3
        if isVisible {
            best = try visibleAimPoint(client, enemy: information, weapon: weapon, skill: skill)
            best.x += 20 * random.signedFraction() * (1 - accuracy)
            best.y += 20 * random.signedFraction() * (1 - accuracy)
            best.z += 10 * random.signedFraction() * (1 - accuracy)
        } else {
            best = state.lastEnemyOrigin
            best.z += 8
            if skill > 0.5, Self.leadsAroundCorners(weapon.number) {
                if let corner = try cornerAimPoint(client) { best = corner }
                accuracy = 1
            }
        }
        try finishAim(client, at: best, isVisible: isVisible, weapon: weapon, accuracy: accuracy)
    }

    /// Returns `true` if bots shoot a weapon around corners at a hidden enemy; otherwise, `false`.
    ///
    /// - Parameter weapon: The weapon's `WP_*` number.
    /// - Returns: `true` for the BFG, the rocket launcher and the grenade launcher; otherwise, `false`.
    private static func leadsAroundCorners(_ weapon: Int32) -> Bool {
        weapon == Weapon.bfg.rawValue || weapon == Weapon.rocketLauncher.rawValue
            || weapon == Weapon.grenadeLauncher.rawValue
    }

    /// Replaces a bot's aim skill and accuracy with those of its weapon, where its character has them.
    ///
    /// - Parameters:
    ///   - character: The bot's character.
    ///   - weapon: The weapon's `WP_*` number.
    ///   - skill: The aim skill, replaced for the grenade launcher, rocket launcher, plasma gun and BFG.
    ///   - accuracy: The aim accuracy, replaced for every weapon but the gauntlet and grappling hook.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func applyWeaponAim(
        _ character: BotCharacterHandle?, weapon: Int32, skill: inout Float, accuracy: inout Float
    ) throws(EngineError) {
        let kinds: (accuracy: BotCharacteristic, skill: BotCharacteristic?)
        switch Weapon(rawValue: weapon) {
        case .machineGun: kinds = (.aimAccuracyMachinegun, nil)
        case .shotgun: kinds = (.aimAccuracyShotgun, nil)
        case .grenadeLauncher: kinds = (.aimAccuracyGrenadeLauncher, .aimSkillGrenadeLauncher)
        case .rocketLauncher: kinds = (.aimAccuracyRocketLauncher, .aimSkillRocketLauncher)
        case .lightningGun: kinds = (.aimAccuracyLightning, nil)
        case .railgun: kinds = (.aimAccuracyRailgun, nil)
        case .plasmaGun: kinds = (.aimAccuracyPlasmaGun, .aimSkillPlasmaGun)
        case .bfg: kinds = (.aimAccuracyBFG, .aimSkillBFG)
        default: return
        }
        accuracy = try boundedCharacteristicFloat(character, kinds.accuracy, minimum: 0, maximum: 1)
        if let kind = kinds.skill { skill = try boundedCharacteristicFloat(character, kind, minimum: 0, maximum: 1) }
    }

    /// Returns where a bot aims at a visible enemy before its aim wanders, as `BotAimAtEnemy` works it out.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - enemy: The enemy's entity information.
    ///   - weapon: The bot's weapon.
    ///   - skill: The bot's aim skill for the weapon.
    /// - Returns: The point: the enemy's middle or head, led for a projectile, or the ground before it.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func visibleAimPoint(
        _ client: Int, enemy: AASEntityInfo, weapon: Quake3BotLibrary.WeaponInformation, skill: Float
    ) throws(EngineError) -> Vector3 {
        let state = bots.states[client]
        var best = enemy.origin
        best.z += 8
        // The projectile's x and y start offsets are ignored.
        var start = state.origin
        start.z += Float(state.currentPlayerState.viewHeight)
        start.z += weapon.offset.z
        let trace = try botTrace(
            from: start, minimums: Vector3(-4, -4, -4), maximums: Vector3(4, 4, 4), to: best, passing: state.entity,
            mask: Self.shotMask)
        // The enemy's middle isn't hit: aim at its head.
        if trace.fraction <= 1 && trace.entity != enemy.number { best.z += 16 }
        if weapon.speed != 0 {
            best = try ledAimPoint(client, enemy: enemy, weapon: weapon, skill: skill, best: best)
        }
        // Splash damage: aim at the ground in front of an enemy not much higher than the bot.
        if skill > 0.6, weapon.projectile.damageType.contains(.radial), enemy.origin.z < state.origin.z + 16 {
            if let ground = try groundAimPoint(client, enemy: enemy, best: best, start: start) { best = ground }
        }
        return best
    }

    /// Sets a bot's aim target and ideal view for the point it aims at, as the end of `BotAimAtEnemy` does.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - best: The point aimed at.
    ///   - isVisible: A Boolean value that indicates whether the bot sees its enemy.
    ///   - weapon: The bot's weapon.
    ///   - accuracy: The bot's aim accuracy so far.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func finishAim(
        _ client: Int, at best: Vector3, isVisible: Bool, weapon: Quake3BotLibrary.WeaponInformation, accuracy: Float
    ) throws(EngineError) {
        let state = bots.states[client]
        if isVisible {
            let trace = try botTrace(
                from: state.eye, minimums: .zero, maximums: .zero, to: best, passing: state.entity,
                mask: Self.shotMask)
            bots.states[client].aimTarget = trace.endPosition
        } else {
            bots.states[client].aimTarget = best
        }
        var direction = best - state.eye
        var accuracy = accuracy
        let number = weapon.number
        if number == Weapon.machineGun.rawValue || number == Weapon.shotgun.rawValue
            || number == Weapon.lightningGun.rawValue || number == Weapon.railgun.rawValue
        {
            let distance = min(direction.length, 150)
            accuracy *= 0.6 + distance / 150 * 0.4
        }
        // Inaccurate bots aim in a direction a little off.
        if accuracy < 0.8 {
            direction.normalize()
            direction.x += 0.3 * random.signedFraction() * (1 - accuracy)
            direction.y += 0.3 * random.signedFraction() * (1 - accuracy)
            direction.z += 0.3 * random.signedFraction() * (1 - accuracy)
        }
        var ideal = GameMath.angles(of: direction)
        // Lower skilled bots take the weapon's spread into account.
        ideal.x += 6 * weapon.verticalSpread * random.signedFraction() * (1 - accuracy)
        ideal.x = GameMath.normalized360(ideal.x)
        ideal.y += 6 * weapon.horizontalSpread * random.signedFraction() * (1 - accuracy)
        ideal.y = GameMath.normalized360(ideal.y)
        bots.states[client].idealViewAngles = ideal
        // A really accurate bot that has seen its enemy for a second turns straight to it in challenge mode.
        guard bots.variables.challenge.integer != 0, accuracy > 0.9,
            state.timers.enemySight < bots.floatTime - 1
        else { return }
        if ideal.x > 180 { ideal.x -= 360 }
        bots.states[client].idealViewAngles = ideal
        bots.states[client].viewAngles = ideal
        try botView(state.client, angles: ideal)
    }
}
