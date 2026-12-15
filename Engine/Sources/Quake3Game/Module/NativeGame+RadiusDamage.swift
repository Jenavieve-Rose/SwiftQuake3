// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns `true` if an explosion at a point reaches an entity's middle, or one of four points beside it;
    /// otherwise, `false` (`CanDamage`, `g_combat.c`).
    ///
    /// The middle of the entity's box is used, because a map model's origin can be 0.
    ///
    /// - Parameters:
    ///   - target: The entity.
    ///   - origin: The explosion.
    /// - Returns: Whether a line from the explosion reaches it through nothing solid.
    /// - Throws: `EngineError` when a trace fails.
    mutating func canDamage(_ target: Int, from origin: Vector3) throws(EngineError) -> Bool {
        let middle = (entities[target].shared.worldMinimums + entities[target].shared.worldMaximums) * 0.5
        let first = try solidTrace(from: origin, to: middle)
        if first.result.fraction == 1 || first.entityNumber == Int32(target) { return true }
        for offset in [Vector3(15, 15, 0), Vector3(15, -15, 0), Vector3(-15, 15, 0), Vector3(-15, -15, 0)] {
            if try solidTrace(from: origin, to: middle + offset).result.fraction == 1 { return true }
        }
        return false
    }

    /// Returns a point trace through solids only, passing no entity.
    ///
    /// - Parameters:
    ///   - start: The start.
    ///   - end: The end.
    /// - Returns: The trace.
    /// - Throws: `EngineError` when the trace fails.
    private mutating func solidTrace(from start: Vector3, to end: Vector3) throws(EngineError) -> GameTrace {
        let query = TraceQuery(start: start, end: end, box: Bounds(minimum: .zero, maximum: .zero), mask: .solid)
        return try services.trace(query, passing: Int32(Self.noEntity), in: &self)
    }

    /// Hurts everything an explosion reaches, less the further it is, and returns `true` if a player other than
    /// the attacker was hit; otherwise, `false` (`G_RadiusDamage`, `g_combat.c`).
    ///
    /// The distance is from the explosion to the nearest point of each entity's box. The push aims 24 units above
    /// the entity's origin, so players fly up.
    ///
    /// - Parameters:
    ///   - origin: The explosion.
    ///   - attacker: The entity that caused it.
    ///   - amount: The damage at the centre.
    ///   - radius: How far it reaches; under 1 is 1.
    ///   - ignored: An entity it leaves alone, such as the one the missile hit.
    ///   - method: What hurt them.
    /// - Returns: Whether it hit a player.
    /// - Throws: `EngineError` as ``damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` does.
    mutating func radiusDamage(
        at origin: Vector3, attacker: Int?, amount: Float, radius: Float, ignoring ignored: Int?,
        method: MethodOfDeath
    ) throws(EngineError) -> Bool {
        let radius = max(radius, 1)
        let reach = Vector3(repeating: radius)
        let box = Bounds(minimum: origin - reach, maximum: origin + reach)
        var hitClient = false
        for number in try services.entities(in: box, limit: entities.count, in: &self)
        where number != ignored && entities[number].takesDamage {
            let low = entities[number].shared.worldMinimums
            let high = entities[number].shared.worldMaximums
            var gap = Vector3.zero
            for axis in 0..<3 {
                if origin[axis] < low[axis] {
                    gap[axis] = low[axis] - origin[axis]
                } else if origin[axis] > high[axis] {
                    gap[axis] = origin[axis] - high[axis]
                }
            }
            let distance = gap.length
            guard distance < radius else { continue }
            let points = amount * (1 - distance / radius)
            guard try canDamage(number, from: origin) else { continue }
            if isAccuracyHit(on: number, by: attacker) { hitClient = true }
            var direction = entities[number].shared.origin - origin
            direction.z += 24
            try damage(
                number, inflictor: nil, attacker: attacker, direction: direction, point: origin,
                amount: Int32(truncating: points), flags: .radius, method: method)
        }
        return hitClient
    }

    /// Returns `true` if a hit counts for the attacker's accuracy: a living player, not the attacker or a
    /// team-mate, that can be hurt; otherwise, `false` (`LogAccuracyHit`, `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - target: The entity hit.
    ///   - attacker: The entity that caused it.
    /// - Returns: Whether the hit counts.
    func isAccuracyHit(on target: Int, by attacker: Int?) -> Bool {
        guard let attacker, entities[target].takesDamage, target != attacker,
            let client = entities[target].client, entities[attacker].client != nil,
            clients[client].playerState[.health] > 0
        else { return false }
        return !areTeamMates(target, attacker)
    }
}
