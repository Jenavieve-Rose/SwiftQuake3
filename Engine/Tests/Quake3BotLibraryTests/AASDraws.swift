// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

/// The random points, lines and choices of the area awareness captures, drawn as `Reference/id/bots_navigation.c`
/// draws them with id's `Q_rand`.
///
/// The capture and the replay must draw in the same order, so each query takes its draws from here alone.
///
/// ```swift
/// var draws = AASDraws(seed: 10)
/// let start = draws.openPoint(in: world, engine: engine)
/// let end = draws.end(near: start)
/// ```
struct AASDraws {
    /// The generator (`Q_rand`).
    private var random: QuakeRandom

    /// Creates the draws of one query.
    ///
    /// - Parameter seed: The query's seed.
    init(seed: Int32) { random = QuakeRandom(seed: seed) }

    /// Returns a whole number from 0 up to, but not including, a count (`Choice`).
    ///
    /// - Parameter count: The count.
    /// - Returns: The number.
    mutating func choice(_ count: Int) -> Int { Int(((random.next() >> 16) & 0xFFFF) % Int32(count)) }

    /// Returns the next number from 0 up to 1 (`Q_random`).
    ///
    /// - Returns: The number.
    mutating func unit() -> Float { random.nextUnit() }

    /// Returns the next number from -1 up to 1 (`Q_crandom`).
    ///
    /// - Returns: The number.
    mutating func signed() -> Float { random.nextSigned() }

    /// Returns the box round every area but the dummy, 64 units larger each way (`WorldBox`).
    ///
    /// - Parameter world: The system.
    /// - Returns: The box's corners: 64 units round the origin when there are no areas.
    static func box(of world: AASWorld) -> (mins: Vector3, maxs: Vector3) {
        var mins = Vector3.zero
        var maxs = Vector3.zero
        for (index, area) in world.file.areas.enumerated() where index > 0 {
            if index == 1 {
                mins = area.mins
                maxs = area.maxs
            }
            for corner in [area.mins, area.maxs] {
                for axis in 0..<3 {
                    if corner[axis] < mins[axis] { mins[axis] = corner[axis] }
                    if corner[axis] > maxs[axis] { maxs[axis] = corner[axis] }
                }
            }
        }
        return (mins - 64, maxs + 64)
    }

    /// Returns a point anywhere in the world's box (`RandomPoint`).
    ///
    /// - Parameter world: The system.
    /// - Returns: The point.
    mutating func point(in world: AASWorld) -> Vector3 {
        let box = Self.box(of: world)
        var point = Vector3.zero
        for axis in 0..<3 { point[axis] = box.mins[axis] + unit() * (box.maxs[axis] - box.mins[axis]) }
        return point
    }

    /// Returns a point in an area, or the last of 32 tries (`OpenPoint`).
    ///
    /// - Parameters:
    ///   - world: The system.
    ///   - engine: Where the system prints.
    /// - Returns: The point.
    mutating func openPoint(in world: AASWorld, engine: CollisionBotImport) -> Vector3 {
        var tries = 0
        while true {
            let point = point(in: world)
            tries += 1
            if world.areaNumber(at: point, engine: engine) != 0 || tries >= 32 { return point }
        }
    }

    /// Returns an end near a start: unmoved, moved only up or down, or moved along every axis, by one of three
    /// reaches (`RandomEnd`).
    ///
    /// - Parameter start: The start.
    /// - Returns: The end.
    mutating func end(near start: Vector3) -> Vector3 {
        let reach: Float = [16, 128, 1024][choice(3)]
        let shape = choice(4)
        var end = start
        guard shape != 0 else { return end }
        for axis in (shape == 1 ? 2 : 0)..<3 { end[axis] = start[axis] + signed() * reach }
        return end
    }
}

extension Array where Element == Float {
    /// The floats' bits as eight hexadecimal digits each, separated by spaces (`WriteFloatBits`).
    var spacedBits: String { map(\.bitPattern.eightHexadecimalDigits).joined(separator: " ") }
}

extension Vector3 {
    /// The components' bits as eight hexadecimal digits each, separated by spaces (`WriteFloatBits`).
    var spacedBits: String { [x, y, z].spacedBits }
}
