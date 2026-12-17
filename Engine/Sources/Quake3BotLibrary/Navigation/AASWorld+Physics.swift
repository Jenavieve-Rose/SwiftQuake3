// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_move.c (`AAS_Accelerate`, `AAS_ApplyFriction`, `AAS_ClipToBBox`)

public import Quake3Foundation

extension AASWorld {
    /// Speeds a velocity up towards a speed in a direction, as Quake II's players did (`AAS_Accelerate`).
    ///
    /// The part of the velocity along `direction` grows by `acceleration` × `frameTime` × `speed`, but never beyond
    /// `speed`; a velocity already that fast along it doesn't change.
    ///
    /// ```swift
    /// AASWorld.accelerate(&velocity, frameTime: 0.1, direction: wish, speed: 320, acceleration: 10)
    /// ```
    ///
    /// - Parameters:
    ///   - velocity: The velocity in units a second, which changes.
    ///   - frameTime: The length of the frame in seconds.
    ///   - direction: The direction asked for, a unit vector.
    ///   - speed: The speed asked for, in units a second.
    ///   - acceleration: How quickly the speed is reached.
    public static func accelerate(
        _ velocity: inout Vector3, frameTime: Float, direction: Vector3, speed: Float, acceleration: Float
    ) {
        let current = velocity.dot(direction)
        let added = speed - current
        if added <= 0 { return }
        var change = acceleration * frameTime * speed
        if change > added { change = added }
        velocity.x += change * direction.x
        velocity.y += change * direction.y
        velocity.z += change * direction.z
    }

    /// Slows a velocity across down by friction for a frame (`AAS_ApplyFriction`).
    ///
    /// A speed below `stopSpeed` is slowed as if it were `stopSpeed`, so slow players stop; the vertical part
    /// doesn't change.
    ///
    /// ```swift
    /// AASWorld.applyFriction(&velocity, friction: 6, stopSpeed: 100, frameTime: 0.1)
    /// ```
    ///
    /// - Parameters:
    ///   - velocity: The velocity in units a second, which changes.
    ///   - friction: How quickly the player slows down.
    ///   - stopSpeed: The least speed friction acts on.
    ///   - frameTime: The length of the frame in seconds.
    public static func applyFriction(_ velocity: inout Vector3, friction: Float, stopSpeed: Float, frameTime: Float) {
        let speed = (velocity.x * velocity.x + velocity.y * velocity.y).squareRoot()
        guard speed != 0 else { return }
        let control = speed < stopSpeed ? stopSpeed : speed
        var newSpeed = speed - frameTime * control * friction
        if newSpeed < 0 { newSpeed = 0 }
        newSpeed /= speed
        velocity.x *= newSpeed
        velocity.y *= newSpeed
    }

    /// Clips a player's straight move against a box, and gives whether the player's box touches it
    /// (`AAS_ClipToBBox`).
    ///
    /// The box is grown by the player's box for its way of being present, and the move tested against the grown
    /// box's faces one axis after another. On a hit the trace ends there, with everything but its fraction and end
    /// cleared. On a miss the trace is still changed: it ends at `end` with a fraction of 1, which is what id's
    /// prediction then sees, so with this event a prediction goes through what it hit.
    ///
    /// - Parameters:
    ///   - trace: The trace of the move, which changes.
    ///   - start: Where the move starts.
    ///   - end: Where it ends.
    ///   - presence: The player's way of being present, which chooses its box.
    ///   - mins: The other box's lower corner, in world coordinates.
    ///   - maxs: The other box's upper corner, in world coordinates.
    ///   - engine: Where a fatal message is printed for an unknown way of being present.
    /// - Returns: Whether the move touches the box.
    public func clipToBox(
        _ trace: inout AASTrace, from start: Vector3, to end: Vector3, presence: AASPresence, mins: Vector3,
        maxs: Vector3, engine: some BotLibraryImport
    ) -> Bool {
        let box = presenceBoundingBox(presence, engine: engine)
        let lowest = mins - box.maxs
        let highest = maxs - box.mins
        trace.endPosition = end
        trace.fraction = 1
        for axis in 0..<3 {
            if start[axis] < lowest[axis] && end[axis] < lowest[axis] { return false }
            if start[axis] > highest[axis] && end[axis] > highest[axis] { return false }
        }
        let direction = end - start
        var fraction: Float = 1
        for axis in 0..<3 {
            let distance = direction[axis] > 0 ? lowest[axis] : highest[axis]
            let front = start[axis] - distance
            let back = end[axis] - distance
            fraction = front / (front - back)
            let next = (axis + 1) % 3
            let middle = start[next] + direction[next] * fraction
            guard middle > lowest[next] && middle < highest[next] else { continue }
            let last = (next + 1) % 3
            let third = start[last] + direction[last] * fraction
            guard third > lowest[last] && third < highest[last] else { continue }
            trace.startsInSolid = false
            trace.fraction = fraction
            trace.entity = 0
            trace.plane = 0
            trace.area = 0
            trace.lastArea = 0
            trace.endPosition = start + direction * fraction
            return true
        }
        return false
    }
}

extension AASTrace {
    /// A trace that hasn't moved: not in solid, a fraction of 0 and everything else 0, as id's code clears one.
    public static let cleared = AASTrace()
}
