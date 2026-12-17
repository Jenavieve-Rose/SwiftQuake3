// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// What the frame planner needs to plan volumetric fog (`r_fog 2`, doc D-21): where fog is, and the world's shadows.
///
/// The scene renderer makes one when a world with fog volumes, or haze, loads under `r_fog 2`, and gives it to the
/// planner (``FramePlanner/volumetric``). Each frame the planner then plans the main view's ``FroxelFrame`` and,
/// with ``shadows``, its shadow maps. Shadows and fog light only matter in fog, so only lights that reach a fog box
/// in ``fogBounds``, or any light when ``hasHaze`` is set, light the fog or get maps.
///
/// ```swift
/// planner.volumetric = VolumetricSetup(fogBounds: boxes, hasHaze: false, shadows: shadows)
/// ```
public struct VolumetricSetup: Sendable {
    /// The boxes of the world's fog volumes, without id's empty first volume.
    public var fogBounds: [Bounds]

    /// A Boolean value that indicates whether haze (`r_fogHaze`) fills the whole world with fog.
    public var hasHaze: Bool

    /// The world's sun and light shadows, or `nil` when it has no sun and `r_fogShadowLights` is 0.
    public var shadows: FogShadowSetup?

    /// Returns `true` if a light's sphere reaches fog: haze, or one of ``fogBounds``; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - origin: The light's centre.
    ///   - radius: Its radius, in world units.
    /// - Returns: Whether the light can shine in fog.
    public func reachesFog(_ origin: Vector3, radius: Float) -> Bool {
        hasHaze
            || fogBounds.contains {
                ShadowCasters.Surface(bounds: $0, indices: 0..<0).isNear(origin, radius: radius)
            }
    }

    /// Returns `true` if a line from the viewer to something in a box may cross fog; otherwise, `false`.
    ///
    /// The test is on boxes: a fog box that overlaps the box around the viewer and the thing may be crossed, and
    /// with haze every line crosses fog. The volume's surfaces work the fog out exactly at each pixel, so a test
    /// that is too generous costs only shading.
    ///
    /// - Parameter bounds: The box around the viewer and the thing, in world units.
    /// - Returns: Whether the fog may lie between them.
    public func mayCrossFog(_ bounds: Bounds) -> Bool {
        hasHaze
            || fogBounds.contains {
                all($0.minimum .<= bounds.maximum) && all(bounds.minimum .<= $0.maximum)
            }
    }
}

/// The froxel volume's part of a frame: the view the grid follows and the lights it adds to fog (doc D-21).
///
/// The frame planner makes it at the frame's ``FramePlan/fogView``; ``FroxelVolume`` reads it as it encodes, and
/// ``FrameBuffers`` copies the lights.
///
/// ```swift
/// frame.volume = FroxelFrame(view: FroxelView(rendered.parameters), lights: lights)
/// ```
public struct FroxelFrame: Equatable, Sendable {
    /// The main view.
    public var view: FroxelView

    /// The dynamic lights that reach fog, at most ``FroxelLighting/lightCapacity``: those with shadow maps first,
    /// in their slots' order.
    public var lights: [FroxelLight]
}
