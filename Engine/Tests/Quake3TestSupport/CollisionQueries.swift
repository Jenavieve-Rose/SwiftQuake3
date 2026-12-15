// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Collision
public import Quake3Foundation

/// The queries of a collision trace, drawn from id's own random numbers.
///
/// `Reference/id/collision.c` draws the same ones from the same seed, so a step of the trace needs only a seed
/// and a count. The order of the draws is part of the format: change both files or neither.
///
/// ```swift
/// var queries = CollisionQueries(map: map, seed: 1)
/// let query = queries.worldTrace(shape: .box)
/// ```
public struct CollisionQueries: ~Copyable {
    /// What the moving box or the target of a trace is.
    public enum Target: String {
        /// The whole map.
        case world

        /// A part of the map that moves.
        case submodel

        /// A box made for the trace.
        case box

        /// A capsule made for the trace.
        case capsule
    }

    /// The contents that a trace stops at, one of which each trace takes.
    private static let masks: [ContentFlags] = [
        ContentFlags(rawValue: .max), .solid, [.solid, .playerClip, .body], [.solid, .body, .corpse],
        [.water, .lava, .slime],
    ]

    /// How far a trace may go along each axis, in world units.
    private static let reaches: [Float] = [16, 128, 1024, 8192]

    /// The map the queries are for.
    public let map: CollisionMap

    /// The source of every draw.
    private var random: QuakeRandom

    /// Creates the queries of a step.
    ///
    /// - Parameters:
    ///   - map: The map.
    ///   - seed: The step's seed.
    public init(map: CollisionMap, seed: Int) {
        self.map = map
        random = QuakeRandom(seed: Int32(seed))
    }

    /// Draws one of several choices (`Choice`).
    ///
    /// - Parameter count: The number of choices.
    /// - Returns: A number from 0 up to, but not including, `count`.
    public mutating func choice(of count: Int) -> Int { Int((random.next() >> 16) & 0xFFFF) % count }

    /// Draws a point in a box (`PointIn`).
    ///
    /// - Parameters:
    ///   - box: The box.
    ///   - margin: How far outside the box the point may be, in world units.
    /// - Returns: The point.
    public mutating func point(in box: Bounds, margin: Float = 0) -> Vector3 {
        var point = Vector3.zero
        for axis in 0..<3 {
            let low = box.minimum[axis] - margin
            let high = box.maximum[axis] + margin
            point[axis] = low + random.nextUnit() * (high - low)
        }
        return point
    }

    /// Draws points until one isn't in a wall, 32 times at most (`OpenPoint`).
    ///
    /// - Returns: The last point.
    public mutating func openPoint() -> Vector3 {
        var point = Vector3.zero
        for _ in 0..<32 {
            point = self.point(in: map.bounds(of: .world))
            let isInWall = map.contents(at: point).contains(.solid)
            if !isInWall, map.leafs[map.leafIndex(at: point)].cluster >= 0 { break }
        }
        return point
    }

    /// Draws a box about the origin: a point, a player, or any size (`RandomBox`).
    ///
    /// - Returns: The box.
    public mutating func box() -> Bounds {
        let shape = choice(of: 6)
        var box = Bounds(minimum: .zero, maximum: .zero)
        if shape == 1 || shape == 2 {
            return Bounds(minimum: Vector3(-15, -15, -24), maximum: Vector3(15, 15, shape == 1 ? 32 : 16))
        }
        guard shape > 2 else { return box }
        for axis in 0..<3 {
            box.maximum[axis] = random.nextUnit() * (shape == 3 ? 8 : 64)
            box.minimum[axis] = shape == 5 ? random.nextUnit() * -64 : -box.maximum[axis]
        }
        return box
    }

    /// Draws the end of a trace: where it starts, above or below, or anywhere (`RandomEnd`).
    ///
    /// - Parameter start: Where the trace starts.
    /// - Returns: The end.
    public mutating func end(from start: Vector3) -> Vector3 {
        let reach = Self.reaches[choice(of: 4)]
        let shape = choice(of: 8)
        var end = start
        guard shape != 0 else { return end }
        for axis in (shape == 1 ? 2 : 0)..<3 { end[axis] = start[axis] + random.nextSigned() * reach }
        return end
    }

    /// Draws where a model is: in its place, moved, or moved and turned (`RandomPlacement`).
    ///
    /// - Returns: The placement.
    public mutating func placement() -> ModelPlacement {
        let shape = choice(of: 4)
        var origin = Vector3.zero
        var angles = Angles(pitch: 0, yaw: 0, roll: 0)
        if shape != 0 { for axis in 0..<3 { origin[axis] = random.nextSigned() * 256 } }
        if shape == 2 { angles.yaw = random.nextSigned() * 360 }
        if shape == 3 {
            angles.pitch = random.nextSigned() * 360
            angles.yaw = random.nextSigned() * 360
            angles.roll = random.nextSigned() * 360
        }
        return ModelPlacement(origin: origin, angles: angles)
    }

    /// Draws one of the map's parts that move.
    ///
    /// - Returns: The part.
    /// - Throws: `EngineError.drop(_:)` when the map has none.
    public mutating func submodel() throws -> ClipModel {
        try map.model(at: 1 + choice(of: max(map.modelCount - 1, 1)))
    }

    /// Draws an angle, or another number with a sign (`Q_crandom`).
    ///
    /// - Parameter reach: The largest size of the number.
    /// - Returns: The number.
    public mutating func signed(upTo reach: Float) -> Float { random.nextSigned() * reach }

    /// Draws the contents that stop a trace (`RandomMask`).
    ///
    /// - Returns: The contents.
    public mutating func mask() -> ContentFlags { Self.masks[choice(of: 5)] }

    /// Draws a trace against the whole map (`TraceWorld`).
    ///
    /// - Parameter shape: What moves.
    /// - Returns: The trace.
    public mutating func worldTrace(shape: TraceQuery.Shape) -> TraceQuery {
        let start = openPoint()
        let end = end(from: start)
        let box = box()
        return TraceQuery(start: start, end: end, box: box, shape: shape, mask: Self.masks[choice(of: 5)])
    }

    /// Draws a trace against a model, first in its place and then moved with the trace (`TraceModel`).
    ///
    /// - Parameters:
    ///   - target: The kind of model.
    ///   - shape: What moves.
    /// - Returns: Both traces.
    /// - Throws: `EngineError.drop(_:)` when the map has no parts that move.
    public mutating func modelTraces(against target: Target, shape: TraceQuery.Shape) throws -> [TraceQuery] {
        let model: ClipModel =
            switch target {
            case .world: .world
            case .submodel: try submodel()
            case .box: .box(box())
            case .capsule: .capsule(box())
            }
        let start = point(in: map.bounds(of: model), margin: 64)
        let end = end(from: start)
        let box = box()
        let mask = Self.masks[choice(of: 5)]
        let placement = placement()
        var query = TraceQuery(start: start, end: end, box: box, shape: shape, mask: mask, model: model)
        let unplaced = query
        query.start += placement.origin
        query.end += placement.origin
        query.placement = placement
        return [unplaced, query]
    }
}
