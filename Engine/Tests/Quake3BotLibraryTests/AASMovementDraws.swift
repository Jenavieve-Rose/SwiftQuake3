// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation

/// The numbers `Reference/id/bots_movement.c` draws for the movement verbs, drawn the same way.
///
/// The C file draws with id's `Q_rand`, `Q_random` and `Q_crandom` from a seed each verb is given, one draw after
/// another in statement order. The replay (`AASReplay+Movement.swift`) makes one of these per verb and draws in the
/// same order, so both sides start from the same points, velocities and commands.
///
/// ```swift
/// var draws = AASMovementDraws(seed: 10)
/// let origin = draws.start(in: world)
/// let velocity = draws.vector(scale: 320)
/// ```
struct AASMovementDraws {
    /// id's generator, at the C file's `seed`.
    private var random: QuakeRandom

    /// Creates the draws of a verb.
    ///
    /// - Parameter seed: The verb's seed.
    init(seed: Int32) { random = QuakeRandom(seed: seed) }

    /// Returns the next raw number of id's generator (`Q_rand`).
    ///
    /// - Returns: The number.
    mutating func raw() -> Int32 { random.next() }

    /// Returns a whole number from 0 up to, but not including, `count` (the C file's `Choice`).
    ///
    /// - Parameter count: The number of choices, at least 1.
    /// - Returns: The choice.
    mutating func choice(_ count: Int) -> Int { Int(((random.next() >> 16) & 0xFFFF) % Int32(count)) }

    /// Returns a number from 0 up to, but not including, 1 (`Q_random`).
    ///
    /// - Returns: The number.
    mutating func unit() -> Float { random.nextUnit() }

    /// Returns a number from -1 up to, but not including, 1 (`Q_crandom`).
    ///
    /// - Returns: The number.
    mutating func signed() -> Float { random.nextSigned() }

    /// Returns a vector whose components are each a signed number times `scale` (the C file's `DrawVector`).
    ///
    /// - Parameter scale: The largest size of a component.
    /// - Returns: The vector.
    mutating func vector(scale: Float) -> Vector3 {
        let x = signed() * scale
        let y = signed() * scale
        let z = signed() * scale
        return Vector3(x, y, z)
    }

    /// Returns a start for a prediction: a reachability's start or end a unit up, an area's centre, or a point
    /// anywhere in the box of the areas (the C file's `Start`).
    ///
    /// - Parameter world: The loaded system.
    /// - Returns: The point.
    mutating func start(in world: AASWorld) -> Vector3 {
        let file = world.file
        let kind = choice(4)
        if kind < 2, file.reachabilities.count > 1 {
            let reach = file.reachabilities[1 + choice(file.reachabilities.count - 1)]
            var origin = kind != 0 ? reach.end : reach.start
            origin.z += 1
            return origin
        }
        if kind == 2, file.areas.count > 1 { return file.areas[1 + choice(file.areas.count - 1)].center }
        var mins = file.areas[1].mins
        var maxs = file.areas[1].maxs
        for area in file.areas.dropFirst() {
            for corner in [area.mins, area.maxs] {
                for axis in 0..<3 {
                    if corner[axis] < mins[axis] { mins[axis] = corner[axis] }
                    if corner[axis] > maxs[axis] { maxs[axis] = corner[axis] }
                }
            }
        }
        var origin = Vector3.zero
        for axis in 0..<3 { origin[axis] = mins[axis] + unit() * (maxs[axis] - mins[axis]) }
        return origin
    }
}
