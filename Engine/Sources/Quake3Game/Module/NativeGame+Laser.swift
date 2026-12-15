// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How far a laser reaches, in units (`target_laser_think`, `g_target.c`).
    static let laserRange: Float = 2048

    /// Sets up a laser a frame later, once its target has spawned (`SP_target_laser`, `g_target.c`).
    ///
    /// - Parameter number: The laser.
    mutating func spawnLaser(_ number: Int) {
        entities[number].think = .startLaser
        entities[number].nextThink = level.time &+ Self.frameTime
    }

    /// Makes a laser a beam aimed at its target, or along its angles, and turns it on when its first spawn flag
    /// is set (`target_laser_start`, `g_target.c`).
    ///
    /// - Parameter number: The laser.
    /// - Throws: `EngineError` as turning it on or off does.
    mutating func startLaser(_ number: Int) throws(EngineError) {
        entities[number].state.entityType = EntityType.beam.rawValue
        if let target = entities[number].target {
            let found = find(target, after: nil, in: \.targetName)
            if found == nil {
                print(
                    "%s at %s: %s is a bad target\n", .string(entities[number].classname ?? ""),
                    .string(vectorText(entities[number].state.origin)), .string(target))
            }
            entities[number].enemy = found
        } else {
            entities[number].moveDirection = Self.moveDirection(clearing: &entities[number].state.angles)
        }
        entities[number].use = .laser
        entities[number].think = .fireLaser
        if entities[number].damage == 0 { entities[number].damage = 1 }
        if entities[number].spawnFlags & 1 != 0 {
            try turnOnLaser(number)
        } else {
            try turnOffLaser(number)
        }
    }

    /// Turns a laser off or on (`target_laser_use`, `g_target.c`).
    ///
    /// - Parameters:
    ///   - number: The laser.
    ///   - activator: The entity that used it, which the laser's damage names.
    /// - Throws: `EngineError` as turning it on or off does.
    mutating func useLaser(_ number: Int, activator: Int?) throws(EngineError) {
        entities[number].activator = activator
        if entities[number].nextThink > 0 {
            try turnOffLaser(number)
        } else {
            try turnOnLaser(number)
        }
    }

    /// Turns a laser on, blaming itself for its damage when nothing used it (`target_laser_on`, `g_target.c`).
    ///
    /// - Parameter number: The laser.
    /// - Throws: `EngineError` as ``fireLaser(_:)`` does.
    private mutating func turnOnLaser(_ number: Int) throws(EngineError) {
        if entities[number].activator == nil { entities[number].activator = number }
        try fireLaser(number)
    }

    /// Turns a laser off (`target_laser_off`, `g_target.c`).
    ///
    /// - Parameter number: The laser.
    /// - Throws: `EngineError` when the server can't unlink it.
    private mutating func turnOffLaser(_ number: Int) throws(EngineError) {
        try services.unlink(handle(of: number), in: &self)
        entities[number].nextThink = 0
    }

    /// Fires a laser for a frame: it hurts the first entity in its way, other than the world, and ends where it
    /// hits (`target_laser_think`, `g_target.c`).
    ///
    /// A laser with a target aims at the middle of the target's box.
    ///
    /// - Parameter number: The laser.
    /// - Throws: `EngineError` when the trace or the link fails, or as the damage does.
    mutating func fireLaser(_ number: Int) throws(EngineError) {
        let origin = entities[number].state.origin
        if let enemy = entities[number].enemy {
            var point = entities[enemy].state.origin + entities[enemy].shared.minimums * 0.5
            point += entities[enemy].shared.maximums * 0.5
            var direction = point - origin
            direction.normalize()
            entities[number].moveDirection = direction
        }
        let direction = entities[number].moveDirection
        let mask: ContentFlags = [.solid, .body, .corpse]
        let query = TraceQuery(start: origin, end: origin + direction * Self.laserRange, mask: mask)
        let trace = try services.trace(query, passing: Int32(number), in: &self)
        if trace.entityNumber != 0 {
            try damage(
                Int(trace.entityNumber), inflictor: number, attacker: entities[number].activator,
                direction: direction, point: trace.result.endPosition, amount: entities[number].damage,
                flags: .noKnockback, method: .targetLaser)
        }
        entities[number].state.origin2 = trace.result.endPosition
        try services.link(handle(of: number), in: &self)
        entities[number].nextThink = level.time &+ Self.frameTime
    }
}
