// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Moves an item or a body that falls and bounces, then runs its think (`G_RunItem`, `g_items.c`).
    ///
    /// Step 7.7d ports it because the bodies in the body queue fall this way. An entity that came to rest has a
    /// stationary trajectory until its ground goes, when it falls again. One that falls into a no-drop volume is
    /// freed.
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when a trace, the think or a flag's return fails.
    mutating func runItem(_ number: Int) throws(EngineError) {
        if entities[number].state.groundEntity == -1
            && entities[number].state.position.kind != TrajectoryKind.gravity.rawValue
        {
            entities[number].state.position.kind = TrajectoryKind.gravity.rawValue
            entities[number].state.position.time = level.time
        }
        if entities[number].state.position.kind == TrajectoryKind.stationary.rawValue { return try runThink(number) }
        let item = entities[number]
        let origin = item.state.position.position(at: level.time)
        let mask =
            item.clipMask != 0
            ? ContentFlags(rawValue: UInt32(bitPattern: item.clipMask)) : ContentFlags.playerSolid.subtracting(.body)
        let box = Bounds(minimum: item.shared.minimums, maximum: item.shared.maximums)
        let query = TraceQuery(start: item.shared.origin, end: origin, box: box, mask: mask)
        let trace = try services.trace(query, passing: item.shared.owner, in: &self)
        entities[number].shared.origin = trace.result.endPosition
        let fraction = trace.result.startsInSolid ? 0 : trace.result.fraction
        try services.link(handle(of: number), in: &self)
        try runThink(number)
        guard fraction != 1 else { return }
        let contents = try services.contents(at: entities[number].shared.origin, passing: -1, in: &self)
        if contents.contains(.noDrop) {
            if let index = entities[number].item, GameItem.all[index].kind == .team {
                return try freeTeamItem(number)
            }
            return try freeEntity(number)
        }
        bounceItem(number, trace: trace, fraction: fraction)
    }

    /// Bounces a falling item or body off what it hit, keeping ``GameEntity/physicsBounce`` of its speed
    /// (`G_BounceItem`, `g_items.c`).
    ///
    /// One that lands on a floor slower than 40 units a second upwards comes to rest a unit above it.
    ///
    /// - Parameters:
    ///   - number: The entity.
    ///   - trace: The trace that hit.
    ///   - fraction: How far along the frame's move it hit.
    private mutating func bounceItem(_ number: Int, trace: GameTrace, fraction: Float) {
        // id adds in float and truncates the sum, which can round up to the next millisecond.
        let hitTime = Int32(
            truncating: Float(level.previousTime) + Float(level.time &- level.previousTime) * fraction)
        let velocity = entities[number].state.position.velocity(at: hitTime)
        let normal = trace.normal
        let dot = velocity.dot(normal)
        entities[number].state.position.delta = (velocity + normal * (-2 * dot)) * entities[number].physicsBounce
        if normal.z > 0 && entities[number].state.position.delta.z < 40 {
            var end = trace.result.endPosition
            end.z += 1
            setOrigin(of: number, to: GameMath.truncated(end))
            entities[number].state.groundEntity = trace.entityNumber
            return
        }
        entities[number].shared.origin += normal
        entities[number].state.position.base = entities[number].shared.origin
        entities[number].state.position.time = level.time
    }
}
