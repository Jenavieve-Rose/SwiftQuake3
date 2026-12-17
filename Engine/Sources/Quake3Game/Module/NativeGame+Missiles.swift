// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// A projectile a weapon fires, with what id's `fire_*` functions give it (`g_missile.c`).
///
/// ``NativeGame/fireMissile(_:from:aim:)`` spawns one. Every kind starts 50 milliseconds along its path, so it
/// moves on its first frame.
///
/// ```swift
/// try fireMissile(.rocket, from: number, aim: aim)
/// ```
enum MissileKind: CaseIterable {
    /// A plasma bolt (`fire_plasma`).
    case plasma

    /// A grenade, which bounces and falls (`fire_grenade`).
    case grenade

    /// A BFG ball (`fire_bfg`).
    case bfg

    /// A rocket (`fire_rocket`).
    case rocket

    /// The grappling hook (`fire_grapple`).
    case hook

    /// The entity's class name, by which a missile's impact knows the hook.
    var classname: String {
        switch self {
        case .plasma: "plasma"
        case .grenade: "grenade"
        case .bfg: "bfg"
        case .rocket: "rocket"
        case .hook: "hook"
        }
    }

    /// The weapon that fires it.
    var weapon: Weapon {
        switch self {
        case .plasma: .plasmaGun
        case .grenade: .grenadeLauncher
        case .bfg: .bfg
        case .rocket: .rocketLauncher
        case .hook: .grapplingHook
        }
    }

    /// How long it flies before it explodes or, for the hook, lets go, in milliseconds.
    var lifetime: Int32 {
        switch self {
        case .grenade: 2500
        case .rocket: 15000
        default: 10000
        }
    }

    /// Its speed in units a second.
    var speed: Float {
        switch self {
        case .plasma, .bfg: 2000
        case .grenade: 700
        case .rocket: 900
        case .hook: 800
        }
    }

    /// The damage of a direct hit, its splash damage, and the splash's radius; the hook does none.
    var damage: (direct: Int32, splash: Int32, radius: Int32) {
        switch self {
        case .plasma: (20, 15, 20)
        case .grenade: (100, 100, 150)
        case .bfg: (100, 100, 120)
        case .rocket: (100, 100, 120)
        case .hook: (0, 0, 0)
        }
    }

    /// What a direct hit and the splash count as.
    var methods: (direct: MethodOfDeath, splash: MethodOfDeath) {
        switch self {
        case .plasma: (.plasma, .plasmaSplash)
        case .grenade: (.grenade, .grenadeSplash)
        case .bfg: (.bfg, .bfgSplash)
        case .rocket: (.rocket, .rocketSplash)
        case .hook: (.grapple, .unknown)
        }
    }
}

extension NativeGame {
    /// How far along its path a new missile starts, in milliseconds (`MISSILE_PRESTEP_TIME`, `g_missile.c`).
    static let missilePrestepTime: Int32 = 50

    /// Spawns a missile at the muzzle, flying along the aim, with its damage multiplied by quad damage
    /// (`fire_plasma`, `fire_grenade`, `fire_bfg`, `fire_rocket` and `fire_grapple`, `g_missile.c`, with the
    /// weapons' fire functions of `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - kind: The missile.
    ///   - number: The player's entity.
    ///   - aim: The shot; its direction is normalised again.
    /// - Throws: `EngineError` when there is no free entity.
    mutating func fireMissile(_ kind: MissileKind, from number: Int, aim: WeaponAim) throws(EngineError) {
        var direction = aim.forward
        direction.normalize()
        let missile = try spawn()
        var entity = entities[missile]
        entity.classname = kind.classname
        entity.nextThink = level.time &+ kind.lifetime
        entity.think = kind == .hook ? .freeHook : .explodeMissile
        entity.state.entityType = EntityType.missile.rawValue
        entity.shared.serverFlags = .useCurrentOrigin
        entity.state.weapon = kind.weapon.rawValue
        if kind == .grenade { entity.state.entityFlags = EntityFlags.bounceHalf.rawValue }
        entity.shared.owner = Int32(number)
        entity.parent = number
        entity.damage = aim.scaled(kind.damage.direct)
        entity.splashDamage = aim.scaled(kind.damage.splash)
        entity.splashRadius = kind.damage.radius
        entity.methodOfDeath = kind.methods.direct.rawValue
        if kind != .hook { entity.splashMethodOfDeath = kind.methods.splash.rawValue }
        entity.clipMask = Int32(bitPattern: ContentFlags.shot.rawValue)
        entity.targetEntity = nil
        entity.state.position.kind = (kind == .grenade ? TrajectoryKind.gravity : .linear).rawValue
        entity.state.position.time = level.time &- Self.missilePrestepTime
        if kind == .hook { entity.state.otherEntity = Int32(number) }
        entity.state.position.base = aim.muzzle
        entity.state.position.delta = GameMath.truncated(direction * kind.speed)
        entity.shared.origin = aim.muzzle
        entities[missile] = entity
        if kind == .hook, let client = entities[number].client { clients[client].hook = missile }
    }

    /// Moves a missile along its path for the frame, and makes it hit what it reaches (`G_RunMissile`,
    /// `g_missile.c`).
    ///
    /// A missile that hits a sky, or anything that makes no impact, disappears.
    ///
    /// - Parameter number: The missile.
    /// - Throws: `EngineError` when a trace fails or the impact does.
    mutating func runMissile(_ number: Int) throws(EngineError) {
        let missile = entities[number]
        let origin = missile.state.position.position(at: level.time)
        let passing = missile.targetEntity.map(Int32.init) ?? missile.shared.owner
        let box = Bounds(minimum: missile.shared.minimums, maximum: missile.shared.maximums)
        let mask = ContentFlags(rawValue: UInt32(bitPattern: missile.clipMask))
        var trace = try services.trace(
            TraceQuery(start: missile.shared.origin, end: origin, box: box, mask: mask), passing: passing, in: &self)
        var fraction = trace.result.fraction
        if trace.result.startsInSolid || trace.result.isAllSolid {
            let start = missile.shared.origin
            trace = try services.trace(
                TraceQuery(start: start, end: start, box: box, mask: mask), passing: passing, in: &self)
            fraction = 0
        } else {
            entities[number].shared.origin = trace.result.endPosition
        }
        try services.link(handle(of: number), in: &self)
        if fraction != 1 {
            if trace.result.surfaceFlags.contains(.noImpact) {
                if let parent = missile.parent, let client = entities[parent].client, clients[client].hook == number {
                    clients[client].hook = nil
                }
                return try freeEntity(number)
            }
            try missileImpact(number, trace: trace, fraction: fraction)
            if entities[number].state.entityType != EntityType.missile.rawValue { return }
        }
        try runThink(number)
    }

    /// Bounces a missile off what it hit, losing speed if it bounces by half (`G_BounceMissile`, `g_missile.c`).
    ///
    /// A half-bouncing grenade slower than 40 units a second on a floor stops there.
    ///
    /// - Parameters:
    ///   - number: The missile.
    ///   - trace: The trace that hit.
    ///   - fraction: How far along the frame's move it hit.
    private mutating func bounceMissile(_ number: Int, trace: GameTrace, fraction: Float) {
        // id adds in float and truncates the sum, which can round up to the next millisecond.
        let hitTime = Int32(
            truncating: Float(level.previousTime) + Float(level.time &- level.previousTime) * fraction)
        let velocity = entities[number].state.position.velocity(at: hitTime)
        let normal = trace.normal
        let dot = velocity.dot(normal)
        entities[number].state.position.delta = velocity + normal * (-2 * dot)
        if entities[number].state.entityFlags & EntityFlags.bounceHalf.rawValue != 0 {
            entities[number].state.position.delta *= 0.65
            if normal.z > 0.2 && entities[number].state.position.delta.length < 40 {
                return setOrigin(of: number, to: trace.result.endPosition)
            }
        }
        entities[number].shared.origin += normal
        entities[number].state.position.base = entities[number].shared.origin
        entities[number].state.position.time = level.time
    }

    /// Explodes a missile where it is, as when its time runs out (`G_ExplodeMissile`, `g_missile.c`).
    ///
    /// - Parameter number: The missile.
    /// - Throws: `EngineError` as ``radiusDamage(at:attacker:amount:radius:ignoring:method:)`` does.
    mutating func explodeMissile(_ number: Int) throws(EngineError) {
        let origin = GameMath.truncated(entities[number].state.position.position(at: level.time))
        setOrigin(of: number, to: origin)
        entities[number].state.entityType = EntityType.general.rawValue
        addEvent(EntityEvent.missileMiss.rawValue, parameter: directionByte(Vector3(0, 0, 1)), to: number)
        entities[number].freeAfterEvent = true
        try splash(from: number, at: entities[number].shared.origin, ignoring: nil, countsHit: true)
        try services.link(handle(of: number), in: &self)
    }

    /// Hurts what a missile's splash reaches, and counts a hit for its owner when told to.
    ///
    /// - Parameters:
    ///   - number: The missile.
    ///   - origin: The explosion.
    ///   - ignored: The entity the missile hit, which the splash leaves alone.
    ///   - countsHit: Whether a player hit counts for the owner's accuracy.
    /// - Throws: `EngineError` as ``radiusDamage(at:attacker:amount:radius:ignoring:method:)`` does.
    private mutating func splash(
        from number: Int, at origin: Vector3, ignoring ignored: Int?, countsHit: Bool
    ) throws(EngineError) {
        let missile = entities[number]
        guard missile.splashDamage != 0 else { return }
        let method = MethodOfDeath(rawValue: missile.splashMethodOfDeath) ?? .unknown
        let hit = try radiusDamage(
            at: origin, attacker: missile.parent, amount: Float(missile.splashDamage),
            radius: Float(missile.splashRadius), ignoring: ignored, method: method)
        if hit && countsHit, let client = entities[Int(missile.shared.owner)].client {
            clients[client].accuracyHits &+= 1
        }
    }

    /// Makes a missile hit what its trace reached: it bounces, hurts and explodes, or the hook catches
    /// (`G_MissileImpact`, `g_missile.c`).
    ///
    /// - Parameters:
    ///   - number: The missile.
    ///   - trace: The trace that hit.
    ///   - fraction: How far along the frame's move it hit.
    /// - Throws: `EngineError` when the damage fails or there is no free entity for the hook's event.
    private mutating func missileImpact(_ number: Int, trace: GameTrace, fraction: Float) throws(EngineError) {
        let other = Int(trace.entityNumber)
        let bounces = EntityFlags.bounce.union(.bounceHalf).rawValue
        if !entities[other].takesDamage && entities[number].state.entityFlags & bounces != 0 {
            bounceMissile(number, trace: trace, fraction: fraction)
            addEvent(EntityEvent.grenadeBounce.rawValue, parameter: 0, to: number)
            return
        }
        let owner = Int(entities[number].shared.owner)
        var hitClient = false
        if entities[other].takesDamage && entities[number].damage != 0 {
            if isAccuracyHit(on: other, by: owner), let client = entities[owner].client {
                clients[client].accuracyHits &+= 1
                hitClient = true
            }
            var velocity = entities[number].state.position.velocity(at: level.time)
            if velocity.length == 0 { velocity.z = 1 }
            try damage(
                other, inflictor: number, attacker: owner, direction: velocity, point: entities[number].state.origin,
                amount: entities[number].damage,
                method: MethodOfDeath(rawValue: entities[number].methodOfDeath) ?? .unknown)
        }
        if entities[number].classname == "hook" { return try catchHook(number, on: other, trace: trace) }
        let normal = directionByte(trace.normal)
        if entities[other].takesDamage && entities[other].client != nil {
            addEvent(EntityEvent.missileHit.rawValue, parameter: normal, to: number)
            entities[number].state.otherEntity = Int32(other)
        } else if trace.result.surfaceFlags.contains(.metalSteps) {
            addEvent(EntityEvent.missileMissMetal.rawValue, parameter: normal, to: number)
        } else {
            addEvent(EntityEvent.missileMiss.rawValue, parameter: normal, to: number)
        }
        entities[number].freeAfterEvent = true
        entities[number].state.entityType = EntityType.general.rawValue
        // id snaps the trace's end towards the start and then places the missile at the end it snapped.
        let point = snapped(trace.result.endPosition, towards: entities[number].state.position.base)
        setOrigin(of: number, to: point)
        try splash(from: number, at: point, ignoring: other, countsHit: !hitClient)
        try services.link(handle(of: number), in: &self)
    }
}
