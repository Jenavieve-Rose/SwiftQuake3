// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// One shadow-mapped model shadow under `cg_shadows 4` (doc D-22): a group of models, the sphere around them and
/// the direction their light comes from.
///
/// The view front end makes one for each group of shadowed models it draws, a player's legs, torso, head and gun
/// together, as they share a lighting origin. The shadow is cast along the group's own light from the light grid,
/// as id's stencil shadows were (`RB_ShadowTessEnd`, `tr_shadows.c`), kept from growing too long by id's rule for
/// planar shadows (``castDirection(_:)``).
///
/// Its map is an orthographic projection along that light: x and y cover the sphere's cross-section, and depth runs
/// from the sphere's side nearest the light to ``reach`` past its far side (``mapFromWorld``). Two layers are drawn
/// for each shadow: the models, and the world inside the same box. A world point is darkened when a model is nearer
/// the light than it and no world surface is: only the first surface the shadow falls on darkens, never a floor
/// below or the far side of a wall.
///
/// ```swift
/// let shadow = ModelShadow(centre: origin, radius: 40, lightDirection: light.direction)
/// let place = shadow.mapFromWorld * SIMD4(point, 1)
/// ```
public struct ModelShadow: Equatable, Sendable {
    /// The texels a side of each of a shadow's two layers.
    public static let resolution = 512

    /// The most shadows a frame draws: the nearest groups to the viewer.
    public static let maximumCount = 16

    /// How far past the models' sphere a shadow reaches along its light, in world units, where it has faded away.
    public static let reach: Float = 192

    /// How far past the models a shadow keeps its full strength before it fades, in world units.
    public static let fadeStart: Float = 48

    /// How far from the viewer a group can be and still cast, in world units.
    public static let maximumDistance: Float = 2048

    /// The centre of the sphere around the group's models, in world units.
    public var centre: Vector3

    /// The radius of the sphere around the group's models, in world units.
    public var radius: Float

    /// The unit direction the shadow's light comes from, after ``castDirection(_:)``.
    public var direction: Vector3

    /// Creates a shadow.
    ///
    /// - Parameters:
    ///   - centre: The centre of the sphere around the models, in world units.
    ///   - radius: Its radius, in world units.
    ///   - lightDirection: The direction the models' light comes from in world space, as the light grid gives it.
    public init(centre: Vector3, radius: Float, lightDirection: Vector3) {
        self.centre = centre
        self.radius = max(radius, 1)
        direction = Self.castDirection(lightDirection)
    }

    /// Returns the direction a shadow is cast from: the models' light kept at least as high as id kept planar
    /// shadows' (`RB_ProjectionShadowDeform`, `tr_shadows.c`).
    ///
    /// id moved a light whose height above the ground was under 0.5 up by the difference, so that shadows didn't
    /// get too long or turn upward; the result is made unit length here. A light without a direction shines from
    /// straight above.
    ///
    /// ```swift
    /// ModelShadow.castDirection(Vector3(1, 0, 0))  // (0.894, 0, 0.447): moved up by 0.5
    /// ```
    ///
    /// - Parameter light: The direction the light comes from, in world space.
    /// - Returns: The direction the shadow is cast from, of unit length.
    public static func castDirection(_ light: Vector3) -> Vector3 {
        var light = light
        if light.z < 0.5 { light.z += 0.5 - light.z }
        let length = simd_length(light)
        return length > 0 ? light / length : Vector3(0, 0, 1)
    }

    /// The world units the map's depth spans: the sphere's diameter and the reach past it.
    public var depthLength: Float { 2 * radius + Self.reach }

    /// The matrix from world space to the map's clip space.
    ///
    /// x and y run from -1 to 1 across the sphere's cross-section, seen from the light; z runs from 0 at the
    /// sphere's side nearest the light to 1 at ``reach`` past its far side.
    public var mapFromWorld: simd_float4x4 {
        let away = -direction
        let helper = abs(away.z) < 0.9 ? Vector3(0, 0, 1) : Vector3(1, 0, 0)
        let right = simd_normalize(simd_cross(away, helper))
        let up = simd_cross(right, away)
        let rows = [
            SIMD4(right / radius, -simd_dot(right, centre) / radius),
            SIMD4(up / radius, -simd_dot(up, centre) / radius),
            SIMD4(away / depthLength, (radius - simd_dot(away, centre)) / depthLength),
            SIMD4<Float>(0, 0, 0, 1),
        ]
        return simd_float4x4(rows: rows)
    }

    /// The centre of a sphere that holds the shadow's whole box, in world units.
    public var boxCentre: Vector3 { centre - direction * (Self.reach / 2) }

    /// The radius of a sphere around ``boxCentre`` that holds the shadow's whole box, in world units.
    public var boxRadius: Float {
        let halfDepth = depthLength / 2
        return (2 * radius * radius + halfDepth * halfDepth).squareRoot()
    }

    /// Returns `true` if the shadow's box may reach into a box; otherwise, `false`.
    ///
    /// - Parameter bounds: The box, in world units.
    /// - Returns: Whether the sphere around the shadow's box touches it.
    public func mayReach(_ bounds: Bounds) -> Bool {
        let nearest = simd_clamp(boxCentre, bounds.minimum, bounds.maximum)
        return simd_length_squared(nearest - boxCentre) <= boxRadius * boxRadius
    }

    /// Returns what the shaders read of the shadow.
    ///
    /// - Parameter count: The number of the frame's shadows.
    /// - Returns: The shadow's projection and fading, with `count`.
    func data(count: Int) -> ModelShadowData {
        ModelShadowData(
            mapFromWorld: mapFromWorld,
            parameters: SIMD4(depthLength, Self.reach, Self.fadeStart, Float(count)))
    }
}

/// The model shadows of one view, and which shadow each of its entities belongs to.
///
/// The view front end makes it under `cg_shadows 4` for a view of the world that isn't a portal's
/// (``RenderedView/modelShadows``); the frame planner draws each entity's batches into its shadow's map.
///
/// ```swift
/// if let slot = rendered.modelShadows.slot(of: entity) { … }
/// ```
public struct ModelShadowList: Equatable, Sendable {
    /// The view's shadows, nearest the viewer first.
    public var shadows: [ModelShadow] = []

    /// The index in ``shadows`` of each entity's shadow, by entity number, or -1 for an entity that casts none.
    public var slots: [Int] = []

    /// Creates an empty list.
    public init() {}

    /// Returns the shadow an entity's models are drawn into.
    ///
    /// - Parameter entity: The entity's number in the view.
    /// - Returns: Its index in ``shadows``, or `nil` when it casts none.
    public func slot(of entity: Int) -> Int? {
        guard slots.indices.contains(entity), slots[entity] >= 0 else { return nil }
        return slots[entity]
    }
}

/// One model shadow as the shaders read it: `ModelShadowData` in `Shaders/ShaderTypes.h`.
///
/// 80 bytes, 16-byte aligned. ``ModelShadow/data(count:)`` makes one for each shadow of a frame, which the frame's
/// buffers hold for the maps' vertex stages and the receiving pass's fragments.
///
/// ```swift
/// let data = shadows.map { $0.data(count: shadows.count) }
/// ```
struct ModelShadowData: BitwiseCopyable, Equatable, Sendable {
    /// The matrix from world space to the map's clip space (``ModelShadow/mapFromWorld``).
    var mapFromWorld: simd_float4x4

    /// The fading of the shadow and the frame's count.
    ///
    /// - x: The world units the map's depth spans.
    /// - y: The distance past the model at which the shadow has faded away.
    /// - z: The distance at which it starts to fade.
    /// - w: The number of the frame's shadows, the same in every entry.
    var parameters: SIMD4<Float>
}
