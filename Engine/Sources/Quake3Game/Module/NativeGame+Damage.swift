// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// How a hurt works, as ``NativeGame/damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` takes it
/// (`DAMAGE_*`, `g_local.h`).
///
/// Explosions give ``radius``; drowning gives ``noArmour``; an attack with no direction behaves as though it
/// had ``noKnockback``.
///
/// ```swift
/// try game.damage(target, inflictor: nil, attacker: nil, amount: 30, flags: .noArmour, method: .water)
/// ```
struct DamageFlags: OptionSet, Sendable {
    /// The bits.
    let rawValue: Int32

    /// The damage comes from a nearby explosion, which the battle suit stops.
    static let radius = DamageFlags(rawValue: 0x1)

    /// Armour doesn't protect.
    static let noArmour = DamageFlags(rawValue: 0x2)

    /// The target's view kicks but it isn't pushed.
    static let noKnockback = DamageFlags(rawValue: 0x4)

    /// Nothing protects, god mode and friendly fire included.
    static let noProtection = DamageFlags(rawValue: 0x8)
}

extension NativeGame {
    /// The flag that keeps an entity from being pushed by damage (`FL_NO_KNOCKBACK`, `g_local.h`).
    static let noKnockbackFlag: Int32 = 0x800

    /// The health at which a corpse is gibbed (`GIB_HEALTH`, `bg_public.h`).
    static let gibHealth: Int32 = -40

    /// The share of damage armour takes, at most what armour there is (`ARMOR_PROTECTION`, `bg_public.h`).
    static let armourProtection: Float = 0.66

    /// Hurts an entity, pushes it, and kills it when its health runs out (`G_Damage`, `g_combat.c`).
    ///
    /// The attacker's handicap scales the damage, unless it hurts itself; a player hurting itself takes half. The
    /// push is the damage, at most 200, scaled by `g_knockback`, and comes even when god mode or a team-mate
    /// stops the damage. Armour takes two thirds, rounded up, of what is left. A shootable mover has no health:
    /// damage uses it instead, while it rests at its first position.
    ///
    /// ```swift
    /// try game.damage(target, inflictor: shooter, attacker: shooter, direction: forward, point: trace.endPosition,
    ///     amount: 100, method: .railgun)
    /// ```
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - inflictor: The entity that hit it, such as a rocket; `nil` is the world.
    ///   - attacker: The entity that caused it, such as the rocket's owner; `nil` is the world.
    ///   - direction: The way the attack went, of any length; `nil` for none, which pushes nothing.
    ///   - point: Where it hit; id passes it on but never uses it.
    ///   - amount: The damage before the handicap and armour.
    ///   - flags: How the damage works.
    ///   - method: What hurt it, for the obituary.
    /// - Returns: `direction` as id's `G_Damage` leaves the vector it is given: normalised in place once the
    ///   damage gets past the checks for a target that can't be hurt, the intermission, a mover and a player
    ///   who is no-clipping, and unchanged before that. A caller that passes the same vector again, as the
    ///   shotgun's pellets and the railgun's hits pass the shared `forward` in `g_weapon.c`, carries this on,
    ///   because normalising an already normalised vector can change its last bit.
    /// - Throws: `EngineError` as dying and a mover's use do, and `EngineError.drop` for a pain function, which
    ///   Phase 17 ports.
    @discardableResult
    mutating func damage(
        _ target: Int, inflictor: Int?, attacker: Int?, direction: Vector3? = nil, point: Vector3? = nil,
        amount: Int32, flags: DamageFlags = [], method: MethodOfDeath
    ) throws(EngineError) -> Vector3? {
        guard entities[target].takesDamage, level.intermissionQueued == 0 else { return direction }
        let inflictor = inflictor ?? Self.worldEntity
        let attacker = attacker ?? Self.worldEntity
        if entities[target].state.entityType == EntityType.mover.rawValue {
            if let use = entities[target].use, entities[target].moverState == .atFirstPosition {
                try run(use, of: target, other: inflictor, activator: attacker)
            }
            return direction
        }
        var amount = amount
        if let shooter = entities[attacker].client, attacker != target {
            amount = amount &* clients[shooter].playerState[.maximumHealth] / 100
        }
        let client = entities[target].client
        if let client, clients[client].isNoClipping { return direction }
        var flags = flags
        var direction = direction
        if direction == nil { flags.insert(.noKnockback) } else { direction?.normalize() }
        var knockback = min(amount, 200)
        if entities[target].flags & Self.noKnockbackFlag != 0 || flags.contains(.noKnockback) { knockback = 0 }
        if knockback != 0, let client, let direction { push(client, along: direction, by: knockback) }
        if !flags.contains(.noProtection) {
            if target != attacker && areTeamMates(target, attacker) && variable(.friendlyFire).integer == 0 {
                return direction
            }
            if entities[target].flags & Self.godModeFlag != 0 { return direction }
        }
        if let client, clients[client].playerState.powerups[Int(Powerup.battleSuit.rawValue)] != 0 {
            addEvent(EntityEvent.battleSuitSound.rawValue, parameter: 0, to: target)
            if flags.contains(.radius) || method == .falling { return direction }
            amount = Int32(truncating: Float(amount) * 0.5)
        }
        countHit(on: target, by: attacker)
        if target == attacker { amount = Int32(truncating: Float(amount) * 0.5) }
        amount = max(amount, 1)
        let armourSaved = takeArmour(of: target, against: amount, flags: flags)
        let take = amount &- armourSaved
        noteDamage(
            to: target, by: attacker, taken: take, armourSaved: armourSaved, knockback: knockback,
            direction: direction, method: method)
        guard take != 0 else { return direction }
        try reduceHealth(of: target, by: take, inflictor: inflictor, attacker: attacker, method: method)
        return direction
    }

    /// Records a hurt before the health drops: the `g_debugDamage` line, what the player's view shows of it, who
    /// hurt the player last, and in capture the flag a hurt flag carrier (the bookkeeping in `G_Damage`).
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - attacker: The entity that caused it.
    ///   - take: The health it loses.
    ///   - armourSaved: The damage its armour took.
    ///   - knockback: The push it got.
    ///   - direction: The way the attack went, made unit length; `nil` for none.
    ///   - method: What hurt it.
    private mutating func noteDamage(
        to target: Int, by attacker: Int, taken take: Int32, armourSaved: Int32, knockback: Int32,
        direction: Vector3?, method: MethodOfDeath
    ) {
        if variable(.debugDamage).integer != 0 {
            print(
                "%i: client:%i health:%i damage:%i armor:%i\n", .integer(level.time), .integer(Int32(target)),
                .integer(entities[target].health), .integer(take), .integer(armourSaved))
        }
        if let client = entities[target].client {
            clients[client].playerState[.attacker] = Int32(attacker)
            clients[client].damageArmour &+= armourSaved
            clients[client].damageBlood &+= take
            clients[client].damageKnockback &+= knockback
            clients[client].damageFrom = direction ?? entities[target].shared.origin
            clients[client].isDamageFromWorld = direction == nil
            clients[client].lastHurtClient = Int32(attacker)
            clients[client].lastHurtMethod = method.rawValue
        }
        if variable(.gameType).integer == GameType.captureTheFlag.rawValue {
            noteHurtCarrier(target: target, attacker: attacker)
        }
    }

    /// Adds damage's push to a player's velocity, and keeps the player from cancelling it at once.
    ///
    /// - Parameters:
    ///   - client: The player.
    ///   - direction: The way the attack went, normalised.
    ///   - knockback: The push, from 1 to 200.
    private mutating func push(_ client: Int, along direction: Vector3, by knockback: Int32) {
        let mass: Float = 200
        clients[client].playerState.velocity += direction * (variable(.knockback).value * Float(knockback) / mass)
        guard clients[client].playerState.movementTime == 0 else { return }
        clients[client].playerState.movementTime = min(max(knockback &* 2, 50), 200)
        clients[client].playerState.movementFlags |= MovementFlags.knockback.rawValue
    }

    /// Counts a hit on a living player or object for the attacker's hit count, a team-mate's against it.
    ///
    /// id reads the armour of the target's client; every entity this reaches is a player.
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - attacker: The entity that caused it.
    private mutating func countHit(on target: Int, by attacker: Int) {
        let type = entities[target].state.entityType
        guard let shooter = entities[attacker].client, target != attacker, entities[target].health > 0,
            type != EntityType.missile.rawValue, type != EntityType.general.rawValue
        else { return }
        clients[shooter].playerState[.hits] &+= areTeamMates(target, attacker) ? -1 : 1
        let armour = entities[target].client.map { clients[$0].playerState[.armour] } ?? 0
        clients[shooter].playerState[.attackeeArmour] = entities[target].health << 8 | armour
    }

    /// Takes damage from an entity's health, then kills it or runs its pain.
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - take: The damage armour didn't stop, at least 1.
    ///   - inflictor: The entity that hit it.
    ///   - attacker: The entity that caused it.
    ///   - method: What hurt it.
    /// - Throws: `EngineError` as dying does, and `EngineError.drop` for a pain function, which only Team Arena's
    ///   obelisk has (Phase 17).
    private mutating func reduceHealth(
        of target: Int, by take: Int32, inflictor: Int, attacker: Int, method: MethodOfDeath
    ) throws(EngineError) {
        entities[target].health &-= take
        if let client = entities[target].client { clients[client].playerState[.health] = entities[target].health }
        guard entities[target].health <= 0 else {
            if entities[target].pain != nil { throw .drop("Team Arena's modules come in Phase 17: pain") }
            return
        }
        if entities[target].client != nil { entities[target].flags |= Self.noKnockbackFlag }
        entities[target].health = max(entities[target].health, -999)
        entities[target].enemy = attacker
        switch entities[target].die {
        case .player?: try killPlayer(target, inflictor: inflictor, attacker: attacker, method: method)
        case .body?: killBody(target)
        case nil: throw .drop("G_Damage: entity \(target) takes damage but has no die function")
        }
    }

    /// Returns the damage a player's armour takes, and takes it from the armour (`CheckArmor`, `g_combat.c`).
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - amount: The damage.
    ///   - flags: How the damage works; ``DamageFlags/noArmour`` saves nothing.
    /// - Returns: The damage saved: two thirds, rounded up, at most the armour.
    mutating func takeArmour(of target: Int, against amount: Int32, flags: DamageFlags) -> Int32 {
        guard amount != 0, let client = entities[target].client, !flags.contains(.noArmour) else { return 0 }
        let count = clients[client].playerState[.armour]
        let save = min(Int32(truncating: (Float(amount) * Self.armourProtection).rounded(.up)), count)
        clients[client].playerState[.armour] &-= save
        return save
    }
}
