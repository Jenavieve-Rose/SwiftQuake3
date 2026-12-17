// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotAttackMove`, `BotCheckAttack`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The distance a bot tries to keep from its enemy while it fights, in world units (`IDEAL_ATTACKDIST`).
    static let idealAttackDistance: Float = 140

    /// Moves a bot while it fights: chasing, or keeping its distance while strafing (`BotAttackMove`).
    ///
    /// While the chase time runs, the bot moves to where it last saw its enemy. Otherwise a bot below 0.2 attack
    /// skill stands; below 0.4 it walks to or from its enemy; above that it strafes, changing side now and then,
    /// and jumps or crouches as its character likes.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - travelFlags: The travel the bot may use, `TFL_*` bits, for the chase.
    /// - Returns: The move's result: the library's for a chase, otherwise an empty result.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func attackMove(_ client: Int, travelFlags: Int32) throws(EngineError) -> BotMoveResult {
        let now = bots.floatTime
        let enemy = bots.states[client].enemy
        if bots.states[client].timers.attackChase > now {
            // id leaves the chase goal's other fields as they were on its stack; the port clears them.
            var goal = BotGoal()
            goal.entity = Int32(enemy)
            goal.area = bots.states[client].lastEnemyArea
            goal.origin = bots.states[client].lastEnemyOrigin
            goal.mins = Vector3(-8, -8, -8)
            goal.maxs = Vector3(8, 8, 8)
            try setUpForMovement(client)
            return try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
        }
        let result = BotMoveResult()
        let character = bots.states[client].character
        let skill = try boundedCharacteristicFloat(character, .attackSkill, minimum: 0, maximum: 1)
        let jumper = try boundedCharacteristicFloat(character, .jumper, minimum: 0, maximum: 1)
        let croucher = try boundedCharacteristicFloat(character, .croucher, minimum: 0, maximum: 1)
        // A really stupid bot doesn't move.
        if skill < 0.2 { return result }
        try setUpForMovement(client)
        var forward = try botEntityInformation(enemy).origin - bots.states[client].origin
        let distance = forward.normalize()
        let backward = -forward
        let moveType = attackMoveType(client, jumper: jumper, croucher: croucher)
        let isGauntlet = bots.states[client].currentPlayerState.weapon == Weapon.gauntlet.rawValue
        let ideal: Float = isGauntlet ? 0 : Self.idealAttackDistance
        let range: Float = isGauntlet ? 0 : 40
        let moveState = bots.states[client].moveState
        // A stupid bot walks to or from its enemy.
        if skill <= 0.4 {
            if distance > ideal + range,
                try moveBot(moveState, direction: forward, speed: 400, type: moveType)
            {
                return result
            }
            if distance < ideal - range {
                _ = try moveBot(moveState, direction: backward, speed: 400, type: moveType)
            }
            return result
        }
        bots.states[client].timers.attackStrafe += bots.states[client].thinkTime
        var strafeChangeTime = 0.4 + (1 - skill) * 0.2
        if skill > 0.7 { strafeChangeTime += random.signedFraction() * 0.2 }
        // Now and then, flip the strafe direction.
        if bots.states[client].timers.attackStrafe > strafeChangeTime, random.fraction() > 0.935 {
            bots.states[client].flags.formSymmetricDifference(.strafeRight)
            bots.states[client].timers.attackStrafe = 0
        }
        for _ in 0..<2 {
            var horizontal = Vector3(forward.x, forward.y, 0)
            horizontal.normalize()
            var sideways = horizontal.cross(Vector3(0, 0, 1))
            if bots.states[client].flags.contains(.strafeRight) { sideways = -sideways }
            // Now and then go back a little; otherwise get to the ideal distance.
            if random.fraction() > 0.9 {
                sideways += backward
            } else if distance > ideal + range {
                sideways += forward
            } else if distance < ideal - range {
                sideways += backward
            }
            if try moveBot(moveState, direction: sideways, speed: 400, type: moveType) { return result }
            // The move failed: flip the strafe direction.
            bots.states[client].flags.formSymmetricDifference(.strafeRight)
            bots.states[client].timers.attackStrafe = 0
        }
        return result
    }

    /// Chooses whether a fighting bot walks, jumps or crouches, as `BotAttackMove` does.
    ///
    /// A bot that hasn't crouched for a second may jump, or else start crouching for up to five seconds; it
    /// jumps at most once a second.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - jumper: The bot's liking for jumps, 0 to 1.
    ///   - croucher: The bot's liking for crouching, 0 to 1.
    /// - Returns: The move type.
    private mutating func attackMoveType(_ client: Int, jumper: Float, croucher: Float) -> BotMovementType {
        let now = bots.floatTime
        var moveType = BotMovementType.walk
        if bots.states[client].timers.attackCrouch < now - 1 {
            if random.fraction() < jumper {
                moveType = .jump
            } else if bots.states[client].timers.attackCrouch < now - 1 && random.fraction() < croucher {
                // Wait at least a second before crouching again.
                bots.states[client].timers.attackCrouch = now + croucher * 5
            }
        }
        if bots.states[client].timers.attackCrouch > now { moveType = .crouch }
        if moveType == .jump {
            // The bot jumped in the last second.
            if bots.states[client].timers.attackJump > now {
                moveType = .walk
            } else {
                bots.states[client].timers.attackJump = now + 1
            }
        }
        return moveType
    }

    /// Fires a bot's weapon when its aim is good enough and no teammate is in the way (`BotCheckAttack`).
    ///
    /// The bot waits for its reaction time after seeing its enemy or teleporting, and for a tenth of a second
    /// after changing weapons; its fire-throttle characteristic sets how long it fires and waits. It fires when
    /// its aim target is within its field of view (120° near, 50° far) with nothing solid between, and a shot
    /// along its view wouldn't hit a teammate or, with a splash weapon, the bot itself.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func checkAttack(_ client: Int) throws(EngineError) {
        let now = bots.floatTime
        let enemy = bots.states[client].enemy
        _ = try botEntityInformation(enemy)
        let character = bots.states[client].character
        let reactionTime = try boundedCharacteristicFloat(character, .reactionTime, minimum: 0, maximum: 1)
        if bots.states[client].timers.enemySight > now - reactionTime { return }
        if bots.states[client].timers.teleport > now - reactionTime { return }
        // Changing weapons.
        if bots.states[client].timers.weaponChange > now - 0.1 { return }
        if bots.states[client].timers.fireThrottleWait > now { return }
        let throttle = try boundedCharacteristicFloat(character, .fireThrottle, minimum: 0, maximum: 1)
        if bots.states[client].timers.fireThrottleShoot < now {
            if random.fraction() > throttle {
                bots.states[client].timers.fireThrottleWait = now + throttle
                bots.states[client].timers.fireThrottleShoot = 0
            } else {
                bots.states[client].timers.fireThrottleShoot = now + 1 - throttle
                bots.states[client].timers.fireThrottleWait = 0
            }
        }
        let state = bots.states[client]
        let toTarget = state.aimTarget - state.eye
        let squaredDistance = toTarget.dot(toTarget)
        if state.weapon == Weapon.gauntlet.rawValue && squaredDistance > 60 * 60 { return }
        let fieldOfView: Float = squaredDistance < 100 * 100 ? 120 : 50
        let angles = GameMath.angles(of: toTarget)
        if !(try Self.isInFieldOfVision(viewAngles: state.viewAngles, fieldOfView: fieldOfView, angles: angles)) {
            return
        }
        let solid = Int32(bitPattern: ContentFlags([.solid, .playerClip]).rawValue)
        let sight = try botTrace(
            from: state.eye, minimums: .zero, maximums: .zero, to: state.aimTarget, passing: state.client, mask: solid)
        if sight.fraction < 1 && sight.entity != Int32(enemy) { return }
        let weapon = try botWeaponInformation(state.weaponState, weapon: state.weapon)
        let shot = try weaponShot(client, weapon: weapon)
        // A teammate is in the way.
        if shot.entity > 0 && shot.entity <= Int32(Self.clientLimit) && shot.entity != Int32(enemy),
            try isSameTeam(client, entity: Int(shot.entity))
        {
            return
        }
        // The shot won't hit the enemy, or the enemy isn't a player: don't splash the bot itself.
        if shot.entity != Int32(enemy) || enemy >= Self.clientLimit,
            weapon.projectile.damageType.contains(.radial), shot.fraction * 1000 < weapon.projectile.radius
        {
            let points = (Float(weapon.projectile.damage) - 0.5 * shot.fraction * 1000) * 0.5
            if points > 0 { return }
        }
        // A weapon that fires on release is pressed every other frame.
        if !weapon.flags.contains(.fireReleased) || state.flags.contains(.attacked) {
            try botAttack(state.client)
        }
        bots.states[client].flags.formSymmetricDifference(.attacked)
    }

    /// Returns where a shot along a bot's view would go, as `BotCheckAttack` traces it.
    ///
    /// The shot starts at the bot's eye height plus the weapon's offset, 12 units back so that it starts outside
    /// a very close enemy, and goes 1,000 units along the view with an 8-unit box.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - weapon: The bot's weapon.
    /// - Returns: The trace.
    /// - Throws: `EngineError` when the trace fails.
    private mutating func weaponShot(_ client: Int, weapon: Quake3BotLibrary.WeaponInformation) throws(EngineError)
        -> BotTrace
    {
        let state = bots.states[client]
        var start = state.origin
        start.z += Float(state.currentPlayerState.viewHeight)
        let (forward, right, _) = GameMath.directions(of: state.viewAngles)
        let offset = weapon.offset
        start.x += forward.x * offset.x + right.x * offset.y
        start.y += forward.y * offset.x + right.y * offset.y
        start.z += forward.z * offset.x + right.z * offset.y + offset.z
        let end = start + forward * 1000
        start += forward * -12
        return try botTrace(
            from: start, minimums: Vector3(-8, -8, -8), maximums: Vector3(8, 8, 8), to: end, passing: state.entity,
            mask: Self.shotMask)
    }
}
