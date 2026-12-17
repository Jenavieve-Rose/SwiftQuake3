// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// What the frame planner needs each frame to plan volumetric fog's shadows: the world's sun, how many lights get
/// maps, and the world's casters (doc D-21).
///
/// The scene renderer makes one when a world loads under `r_fog 2` and there is something to shadow, as part of the
/// planner's ``VolumetricSetup``; the planner then plans a frame's ``SunFrame`` and ``LightShadow``s from it.
///
/// ```swift
/// let shadows = FogShadowSetup(sun: sun, lightCount: 4, casters: casters)
/// ```
public struct FogShadowSetup: Sendable {
    /// The sun and its static map's projection, or `nil` when the world's sky has no `q3map_sun`.
    public var sun: SunSetup?

    /// The most lights a frame gives maps to, from `r_fogShadowLights`.
    public var lightCount: Int

    /// The world's casters, whose indexes near each light the planner copies into the frame.
    public var casters: ShadowCasters
}

/// A world's sun under volumetric fog: its light and the projection of its static map.
///
/// ```swift
/// let sun = SunSetup(light: material.light, world: SunProjection.world(direction: material.direction, bounds: box))
/// ```
public struct SunSetup: Equatable, Sendable {
    /// The colour of the sun's light, whose length is its strength (`q3map_sun`).
    public var light: Vector3

    /// The projection of the static shadow map, which covers the whole world.
    public var world: SunProjection

    /// The length of the side of the square around the viewer that the map of moving things covers, in world units.
    public static let movingExtent: Float = 2048

    /// The texels a side of the map of moving things.
    public static let movingResolution = 1024

    /// The texels a side of the static map of the world.
    public static let worldResolution = 2048

    /// Returns the sun of a world: the one its first sky with `q3map_sun` gives.
    ///
    /// id's renderer kept the sun of whichever material it parsed last (`tr.sunLight`); a map's sky is the one
    /// material that gives one, so the world's sky is used here.
    ///
    /// - Parameters:
    ///   - world: The loaded world.
    ///   - registry: The materials its surfaces use.
    /// - Returns: The sun, or `nil` when no sky of the world gives one.
    public static func sun(of world: RenderWorld, registry: MaterialRegistry) -> MaterialSun? {
        var seen = Set<Int>()
        for surface in world.surfaces where seen.insert(surface.material.rawValue).inserted {
            let material = registry[surface.material]
            if material.sky != nil, let sun = material.sun, sun.direction != .zero { return sun }
        }
        return nil
    }
}

/// The sun's part of one frame: the projection of its map of moving things.
///
/// The frame planner makes it at the frame's ``FramePlan/fogView``, centred on that view's origin.
/// ``ShadowMaps`` draws the frame's ``FramePlan/shadowCasters`` into the map after the stage maths.
public struct SunFrame: Sendable {
    /// The projection of the map of moving things.
    public var projection: SunProjection
}

/// One dynamic light that gets shadow maps in a frame: six faces in ``ShadowMaps/lightMaps``.
///
/// The frame planner picks the brightest lights of the frame's main view, at most
/// ``FogShadowSetup/lightCount``, and copies the indexes of the world's casters near each into the frame.
public struct LightShadow: Sendable {
    /// The light's six views.
    public var projection: LightProjection

    /// The light's colour, each component from 0 to 1.
    public var colour: Vector3

    /// The light's position in the frame's list, which is also its six faces' place in the maps: faces
    /// `6 * slot` to `6 * slot + 5`.
    public var slot: Int

    /// The indexes in ``FramePlan/indices`` of the world's casters near the light, into
    /// ``ShadowCasters/points``.
    public var worldIndices: Range<Int>
}

/// One batch of a moving thing that casts shadows: an entity's model, or a brush model such as a door.
///
/// Its points are the batch's own in ``FramePlan/vertices``, after any deform has moved them, so its shadow moves as
/// the model does. It is drawn into the sun's map of moving things and into every shadowed light's faces.
public struct ShadowCaster: Sendable {
    /// The batch's vertices in ``FramePlan/vertices``.
    public var vertices: Range<Int>

    /// The batch's indexes in ``FramePlan/indices``, counted from the batch's first vertex.
    public var indices: Range<Int>

    /// The index in ``FramePlan/transforms`` of the matrix from the entity's space to world space.
    public var transform: Int
}
