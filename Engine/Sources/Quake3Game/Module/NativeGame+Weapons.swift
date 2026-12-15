// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// Where a shot starts and which way it goes, worked out once for each shot (the static `forward`, `right`,
/// `up`, `muzzle` and `s_quadFactor` of `g_weapon.c`).
///
/// ``NativeGame/fireWeapon(_:)`` and ``NativeGame/checkGauntletAttack(_:)`` make one from the player's view; the
/// weapon functions read it. The grenade launcher tilts ``forward`` up before it fires.
///
/// ```swift
/// let aim = aim(of: number, quadFactor: 1)
/// let end = aim.muzzle + aim.forward * 8192
/// ```
struct WeaponAim {
    /// The way the player looks, of length 1.
    var forward: Vector3

    /// The player's right, of length 1.
    let right: Vector3

    /// The player's up, of length 1.
    let up: Vector3

    /// Where shots start: 14 units in front of the eye, cut to whole units.
    let muzzle: Vector3

    /// What the quad damage multiplies damage by: `g_quadfactor` with quad damage, otherwise 1.
    let quadFactor: Float

    /// Returns damage multiplied by ``quadFactor``, cut to a whole number as id's `int *= float` does.
    ///
    /// - Parameter damage: The damage without quad damage.
    /// - Returns: The damage the shot does.
    func scaled(_ damage: Int32) -> Int32 { Int32(truncating: Float(damage) * quadFactor) }
}

extension NativeGame {
    /// How far the machine gun's bullets spread (`MACHINEGUN_SPREAD`, `g_weapon.c`).
    static let machineGunSpread: Float = 200

    /// The damage of a pellet of the shotgun (`DEFAULT_SHOTGUN_DAMAGE`, `g_weapon.c`).
    static let shotgunDamage: Int32 = 10

    /// How far the shotgun's pellets spread (`DEFAULT_SHOTGUN_SPREAD`, `bg_public.h`).
    static let shotgunSpread: Float = 700

    /// How many pellets the shotgun fires (`DEFAULT_SHOTGUN_COUNT`, `bg_public.h`).
    static let shotgunPelletCount = 11

    /// How far the lightning gun reaches (`LIGHTNING_RANGE`, `bg_public.h`).
    static let lightningRange: Float = 768

    /// How many entities a rail goes through (`MAX_RAIL_HITS`, `g_weapon.c`).
    static let railHitLimit = 4

    /// Returns the direction byte of a plane's normal for an event's parameter (`DirToByte`, `q_math.c`).
    ///
    /// - Parameter normal: The normal.
    /// - Returns: The byte, from 0 to 161.
    func directionByte(_ normal: Vector3) -> Int32 { Int32(ByteDirection.index(nearest: normal)) }

    /// Returns where a player's shots start and which way they go, for the quad damage factor given
    /// (`AngleVectors` and `CalcMuzzlePoint`, `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - quadFactor: What damage is multiplied by.
    /// - Returns: The aim.
    func aim(of number: Int, quadFactor: Float) -> WeaponAim {
        let viewHeight = entities[number].client.map { clients[$0].playerState.viewHeight } ?? 0
        let viewAngles = entities[number].client.map { clients[$0].playerState.viewAngles } ?? .zero
        let (forward, right, up) = GameMath.directions(of: viewAngles)
        var muzzle = entities[number].state.position.base
        muzzle.z += Float(viewHeight)
        muzzle += forward * 14
        return WeaponAim(
            forward: forward, right: right, up: up, muzzle: GameMath.truncated(muzzle), quadFactor: quadFactor)
    }

    /// Returns a point cut to whole units, rounding each axis towards `target` so it doesn't end inside a wall
    /// (`SnapVectorTowards`, `g_weapon.c`).
    ///
    /// ```swift
    /// snapped(Vector3(1.5, -1.5, 2), towards: .zero)  // (1, -1, 2)
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - target: The point to round towards, such as where the shot came from.
    /// - Returns: The point in whole units.
    func snapped(_ point: Vector3, towards target: Vector3) -> Vector3 {
        var result = point
        for axis in 0..<3 {
            let whole = Float(Int32(truncating: point[axis]))
            result[axis] = target[axis] <= point[axis] ? whole : whole + 1
        }
        return result
    }

    /// Returns a trace of a point through what shots hit, passing one entity.
    ///
    /// - Parameters:
    ///   - start: The start.
    ///   - end: The end.
    ///   - passing: The entity the trace goes through, usually the shooter.
    /// - Returns: The trace.
    /// - Throws: `EngineError` when the trace fails.
    mutating func shotTrace(from start: Vector3, to end: Vector3, passing: Int) throws(EngineError) -> GameTrace {
        let query = TraceQuery(start: start, end: end, box: Bounds(minimum: .zero, maximum: .zero), mask: .shot)
        return try services.trace(query, passing: Int32(passing), in: &self)
    }

    /// Fires a player's weapon: counts the shot, then runs the weapon's fire (`FireWeapon`, `g_weapon.c`).
    ///
    /// The gauntlet does nothing here: ``checkGauntletAttack(_:)`` strikes before the move.
    ///
    /// ```swift
    /// case .fireWeapon?: try fireWeapon(number)
    /// ```
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when a trace fails or there is no free entity for a shot.
    mutating func fireWeapon(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let hasQuad = clients[client].playerState[.quad] != 0
        let weapon = Weapon(rawValue: entities[number].state.weapon)
        if weapon != .grapplingHook && weapon != .gauntlet { clients[client].accuracyShots &+= 1 }
        var aim = aim(of: number, quadFactor: hasQuad ? variable(.quadFactor).value : 1)
        switch weapon {
        case .lightningGun?: try fireLightning(number, aim: aim)
        case .shotgun?: try fireShotgun(number, aim: aim)
        case .machineGun?:
            let damage: Int32 = variable(.gameType).integer != GameType.team.rawValue ? 7 : 5
            try fireBullet(number, aim: aim, spread: Self.machineGunSpread, damage: damage)
        case .grenadeLauncher?:
            aim.forward.z += 0.2
            aim.forward.normalize()
            try fireMissile(.grenade, from: number, aim: aim)
        case .rocketLauncher?: try fireMissile(.rocket, from: number, aim: aim)
        case .plasmaGun?: try fireMissile(.plasma, from: number, aim: aim)
        case .railgun?: try fireRail(number, aim: aim)
        case .bfg?: try fireMissile(.bfg, from: number, aim: aim)
        case .grapplingHook?:
            if !clients[client].isFireHeld && clients[client].hook == nil {
                try fireMissile(.hook, from: number, aim: aim)
            }
            clients[client].isFireHeld = true
        default: break
        }
    }

    /// Returns `true` if a player's gauntlet strikes something that can be hurt, and hurts it; otherwise,
    /// `false` (`CheckGauntletAttack`, `g_weapon.c`).
    ///
    /// The gauntlet reaches 32 units. A player hit shows the hit, even when it can't be hurt.
    ///
    /// - Parameter number: The player's entity.
    /// - Returns: Whether it struck, which lets the move count the attack.
    /// - Throws: `EngineError` as ``damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` does.
    mutating func checkGauntletAttack(_ number: Int) throws(EngineError) -> Bool {
        guard let client = entities[number].client else { return false }
        let start = aim(of: number, quadFactor: 1)
        let trace = try shotTrace(from: start.muzzle, to: start.muzzle + start.forward * 32, passing: number)
        if trace.result.surfaceFlags.contains(.noImpact) { return false }
        let hit = Int(trace.entityNumber)
        if entities[hit].takesDamage && entities[hit].client != nil {
            let mark = try spawnTemporaryEntity(at: trace.result.endPosition, event: .missileHit)
            entities[mark].state.otherEntity = Int32(hit)
            entities[mark].state.eventParameter = directionByte(trace.normal)
            entities[mark].state.weapon = entities[number].state.weapon
        }
        guard entities[hit].takesDamage else { return false }
        var quadFactor: Float = 1
        if clients[client].playerState[.quad] != 0 {
            addEvent(EntityEvent.quadSound.rawValue, parameter: 0, to: number)
            quadFactor = variable(.quadFactor).value
        }
        try damage(
            hit, inflictor: number, attacker: number, direction: start.forward, point: trace.result.endPosition,
            amount: Int32(truncating: 50 * quadFactor), method: .gauntlet)
        return true
    }

    /// Fires one bullet with a random spread, and marks where it hits (`Bullet_Fire`, `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - aim: The shot.
    ///   - spread: How far the bullet may stray, in 16ths of a unit at 8,192 units' range.
    ///   - damage: The damage before quad damage.
    /// - Throws: `EngineError` when a trace fails or there's no free entity for the mark.
    private mutating func fireBullet(_ number: Int, aim: WeaponAim, spread: Float, damage: Int32) throws(EngineError) {
        let amount = aim.scaled(damage)
        var angle = random.fraction() * GameMath.pi * 2
        let up = GameMath.sine(angle) * random.signedFraction() * spread * 16
        angle = GameMath.cosine(angle) * random.signedFraction() * spread * 16
        let end = aim.muzzle + aim.forward * (8192 * 16) + aim.right * angle + aim.up * up
        let trace = try shotTrace(from: aim.muzzle, to: end, passing: number)
        if trace.result.surfaceFlags.contains(.noImpact) { return }
        let hit = Int(trace.entityNumber)
        let point = snapped(trace.result.endPosition, towards: aim.muzzle)
        let mark: Int
        if entities[hit].takesDamage && entities[hit].client != nil {
            mark = try spawnTemporaryEntity(at: point, event: .bulletHitFlesh)
            entities[mark].state.eventParameter = Int32(hit)
            if isAccuracyHit(on: hit, by: number), let client = entities[number].client {
                clients[client].accuracyHits &+= 1
            }
        } else {
            mark = try spawnTemporaryEntity(at: point, event: .bulletHitWall)
            entities[mark].state.eventParameter = directionByte(trace.normal)
        }
        entities[mark].state.otherEntity = Int32(number)
        guard entities[hit].takesDamage else { return }
        try self.damage(
            hit, inflictor: number, attacker: number, direction: aim.forward, point: point, amount: amount,
            method: .machineGun)
    }

    /// Fires the lightning gun, which hurts the first thing within its reach (`Weapon_LightningFire`,
    /// `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - aim: The shot.
    /// - Throws: `EngineError` when a trace fails or there's no free entity for the mark.
    private mutating func fireLightning(_ number: Int, aim: WeaponAim) throws(EngineError) {
        let trace = try shotTrace(from: aim.muzzle, to: aim.muzzle + aim.forward * Self.lightningRange, passing: number)
        guard trace.entityNumber != GameRules.noEntity else { return }
        let hit = Int(trace.entityNumber)
        let point = trace.result.endPosition
        if entities[hit].takesDamage {
            try damage(
                hit, inflictor: number, attacker: number, direction: aim.forward, point: point,
                amount: aim.scaled(8), method: .lightning)
        }
        if entities[hit].takesDamage && entities[hit].client != nil {
            let mark = try spawnTemporaryEntity(at: point, event: .missileHit)
            entities[mark].state.otherEntity = Int32(hit)
            entities[mark].state.eventParameter = directionByte(trace.normal)
            entities[mark].state.weapon = entities[number].state.weapon
            if isAccuracyHit(on: hit, by: number), let client = entities[number].client {
                clients[client].accuracyHits &+= 1
            }
        } else if !trace.result.surfaceFlags.contains(.noImpact) {
            let mark = try spawnTemporaryEntity(at: point, event: .missileMiss)
            entities[mark].state.eventParameter = directionByte(trace.normal)
        }
    }
}
