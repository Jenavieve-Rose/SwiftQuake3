// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The light that falls on an entity: an even ambient part and a part from one direction.
///
/// It holds the lighting fields of id's `trRefEntity_t`.
/// ``EntityLighting`` works it out from the world's light grid and the scene's lights. Colours are on id's
/// 0–255 scale.
public struct EntityLight: Equatable, Sendable {
    /// The light from every side, red, green and blue.
    public var ambient: Vector3

    /// The light from ``direction``, red, green and blue.
    public var directed: Vector3

    /// The direction the directed light comes from, of unit length or zero.
    public var direction: Vector3

    /// Creates a light.
    ///
    /// - Parameters:
    ///   - ambient: The light from every side.
    ///   - directed: The light from `direction`.
    ///   - direction: Where the directed light comes from.
    public init(ambient: Vector3, directed: Vector3, direction: Vector3) {
        self.ambient = ambient
        self.directed = directed
        self.direction = direction
    }
}

/// The lighting of entities from the light grid and dynamic lights (`tr_light.c`).
///
/// The grid holds, for each cell of the map, an ambient colour, a directed colour and the direction it comes
/// from as two angles. A point is lit by blending its cell's eight corners, skipping corners inside walls
/// (`R_SetupEntityLightingGrid`); an entity then gets a minimum of ambient light and the pull of each dynamic
/// light (`R_SetupEntityLighting`). The cgame asks for a point's light through `R_LightForPoint`.
///
/// ```swift
/// let light = EntityLighting.sample(grid, at: origin, ambientScale: 0.6, directedScale: 1)
/// ```
public enum EntityLighting {
    /// How bright a dynamic light is at its radius (`DLIGHT_AT_RADIUS`).
    static let lightAtRadius: Float = 16

    /// The nearest a dynamic light counts as being (`DLIGHT_MINIMUM_RADIUS`).
    static let minimumRadius: Float = 16

    /// The points each task of ``sample(_:at:ambientScale:directedScale:isParallel:)`` lights.
    static let pointsPerTask = 64

    /// Returns the light the grid gives each of many points, split over the machine's cores when `isParallel`
    /// is set (chunk 10.8).
    ///
    /// Each point is lit by ``sample(_:at:ambientScale:directedScale:)`` alone, so the results are the same
    /// whether the ranges of points run at once (`com_parallel 1`) or one after another (`com_parallel 0`).
    ///
    /// ```swift
    /// let lights = EntityLighting.sample(world.lightGrid, at: origins, ambientScale: 0.6, directedScale: 1,
    ///                                    isParallel: true)
    /// ```
    ///
    /// - Parameters:
    ///   - grid: The world's light grid.
    ///   - points: The points, in world units.
    ///   - ambientScale: `r_ambientScale`.
    ///   - directedScale: `r_directedScale`.
    ///   - isParallel: Whether to light the ranges of points at once.
    /// - Returns: Each point's light, in the order of `points`.
    public static func sample(
        _ grid: WorldLightGrid, at points: [Vector3], ambientScale: Float, directedScale: Float, isParallel: Bool
    ) -> [EntityLight] {
        let ranges = ParallelStage.ranges(count: points.count, size: pointsPerTask)
        return ParallelStage.mapNow(ranges, isParallel: isParallel) { range in
            points[range].map { sample(grid, at: $0, ambientScale: ambientScale, directedScale: directedScale) }
        }.flatMap(\.self)
    }

    /// Returns the light the grid gives a point (`R_SetupEntityLightingGrid`).
    ///
    /// - Parameters:
    ///   - grid: The world's light grid.
    ///   - point: The point, in world units.
    ///   - ambientScale: `r_ambientScale`.
    ///   - directedScale: `r_directedScale`.
    /// - Returns: The light, its direction in world space.
    public static func sample(_ grid: WorldLightGrid, at point: Vector3, ambientScale: Float, directedScale: Float)
        -> EntityLight
    {
        let offset = point - grid.origin
        var cell = SIMD3<Int>(repeating: 0)
        var fraction = Vector3.zero
        for axis in 0..<3 {
            let scaled = offset[axis] * grid.inverseCellSize[axis]
            cell[axis] = Int(Double(scaled).rounded(.down))
            fraction[axis] = scaled - Float(cell[axis])
            if cell[axis] < 0 {
                cell[axis] = 0
            } else if cell[axis] >= grid.size[axis] - 1 {
                cell[axis] = grid.size[axis] - 1
            }
        }
        let step = SIMD3(8, 8 * grid.size.x, 8 * grid.size.x * grid.size.y)
        let base = cell.x * step.x + cell.y * step.y + cell.z * step.z
        var ambient = Vector3.zero
        var directed = Vector3.zero
        var direction = Vector3.zero
        var total: Float = 0
        let sine = WaveTables.shared.sine
        for corner in 0..<8 {
            var factor: Float = 1
            var data = base
            for axis in 0..<3 {
                if corner & 1 << axis != 0 {
                    factor *= fraction[axis]
                    data += step[axis]
                } else {
                    factor *= 1 - fraction[axis]
                }
            }
            let bytes = (0..<8).map { grid.byte(at: data + $0) }
            if Int(bytes[0]) + Int(bytes[1]) + Int(bytes[2]) == 0 { continue }  // inside a wall
            total += factor
            ambient += factor * Vector3(Float(bytes[0]), Float(bytes[1]), Float(bytes[2]))
            directed += factor * Vector3(Float(bytes[3]), Float(bytes[4]), Float(bytes[5]))
            let latitude = Int(bytes[7]) * 4
            let longitude = Int(bytes[6]) * 4
            let normal = Vector3(
                sine[(latitude + 256) & 1023] * sine[longitude], sine[latitude] * sine[longitude],
                sine[(longitude + 256) & 1023])
            direction += normal * factor
        }
        if total > 0 && Double(total) < 0.99 {
            let inverse = 1 / total
            ambient *= inverse
            directed *= inverse
        }
        return EntityLight(
            ambient: ambient * ambientScale, directed: directed * directedScale, direction: direction.normalized)
    }

    /// Returns an entity's light, and its ambient light as bytes, with the direction in the entity's own space
    /// (`R_SetupEntityLighting`).
    ///
    /// - Parameters:
    ///   - origin: Where the entity is lit: its origin, or its lighting origin.
    ///   - axis: The entity's axes.
    ///   - lights: The view's dynamic lights.
    ///   - grid: The world's light grid, or `nil` for a view without the world or a map without a grid.
    ///   - mappings: The colour mappings, for the identity light.
    ///   - scales: `r_ambientScale` and `r_directedScale`.
    ///   - sunDirection: The direction used without a grid.
    /// - Returns: The light, and the ambient light as red, green, blue and 255.
    public static func light(
        at origin: Vector3, axis: Axis, lights: [DynamicLight], grid: WorldLightGrid?, mappings: ColorMappings,
        scales: SIMD2<Float>, sunDirection: Vector3 = .zero
    ) -> (light: EntityLight, ambientBytes: SIMD4<UInt8>) {
        var light: EntityLight
        if let grid {
            light = sample(grid, at: origin, ambientScale: scales.x, directedScale: scales.y)
        } else {
            let level = Vector3(repeating: mappings.identityLight * 150)
            light = EntityLight(ambient: level, directed: level, direction: sunDirection)
        }
        light.ambient += mappings.identityLight * 32
        var direction = light.direction * light.directed.length
        for dynamic in lights {
            var toward = dynamic.origin - origin
            var distance = toward.normalize()
            let power = lightAtRadius * (dynamic.radius * dynamic.radius)
            if distance < minimumRadius { distance = minimumRadius }
            let strength = power / (distance * distance)
            light.directed += dynamic.colour * strength
            direction += toward * strength
        }
        light.ambient = pointwiseMin(light.ambient, Vector3(repeating: Float(mappings.identityLightByte)))
        let bytes = SIMD4<UInt8>(
            UInt8(truncatingIfNeeded: Int32(light.ambient.x)), UInt8(truncatingIfNeeded: Int32(light.ambient.y)),
            UInt8(truncatingIfNeeded: Int32(light.ambient.z)), 255)
        direction.normalize()
        light.direction = axis.components(of: direction)
        return (light, bytes)
    }
}
