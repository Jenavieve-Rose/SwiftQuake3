import Quake3Foundation
// SPDX-License-Identifier: GPL-2.0-or-later
public import simd

/// What the froxel volume's kernels read each frame (`FroxelUniforms` in `Shaders/ShaderTypes.h`, doc D-21).
///
/// ``FroxelVolume`` writes one each frame from the frame's ``FroxelFrame``, its own last view and the world's sun
/// and light grid; ``FroxelReference`` reads the same values. Every member is 16 bytes or a matrix, so the layout
/// is the shader's; `shaderLayouts` proves it (T9.5).
///
/// ```swift
/// var uniforms = FroxelUniforms()
/// uniforms.setView(view, previous: nil)
/// let depth = FroxelGrid.depth(ofSlice: 1, uniforms: uniforms)
/// ```
public struct FroxelUniforms: BitwiseCopyable, Equatable, Sendable {
    /// The sun's static shadow map's matrix from world space to its clip space.
    public var sunWorld = matrix_identity_float4x4

    /// The matrix of the sun's map of moving things around the viewer.
    public var sunMoving = matrix_identity_float4x4

    /// The viewer's origin in xyz; w is the depth where the grid's first slice ends (``FroxelGrid/near``).
    public var origin = SIMD4<Float>(0, 0, 0, FroxelGrid.near)

    /// The view's forward axis in xyz; w is the depth where the last slice ends (``FroxelGrid/far``).
    public var forward = SIMD4<Float>(1, 0, 0, FroxelGrid.far)

    /// The view's left axis in xyz; w is the tangent of half the horizontal field of view.
    public var left = SIMD4<Float>(0, 1, 0, 1)

    /// The view's up axis in xyz; w is the tangent of half the vertical field of view.
    public var up = SIMD4<Float>(0, 0, 1, 1)

    /// The last frame's origin in xyz; w is how much of the last frame's light is kept, 0 for none.
    public var previousOrigin = SIMD4<Float>.zero

    /// The last frame's forward axis in xyz; w unused.
    public var previousForward = SIMD4<Float>(1, 0, 0, 0)

    /// The last frame's left axis in xyz; w is its horizontal tangent.
    public var previousLeft = SIMD4<Float>(0, 1, 0, 1)

    /// The last frame's up axis in xyz; w is its vertical tangent.
    public var previousUp = SIMD4<Float>(0, 0, 1, 1)

    /// The direction towards the sun in xyz; w is 1 with a sun, 0 without.
    public var sunDirection = SIMD4<Float>.zero

    /// The sun's light in rgb, 1 for full strength; w is 1 when the map of moving things is drawn this frame.
    public var sunLight = SIMD4<Float>.zero

    /// Shadow biases: x for the sun's static map, y for its moving map, in depth units; z for lights, in world
    /// units; w is the light maps' near distance (``LightProjection/near``).
    public var shadowBias = SIMD4<Float>(0, 0, FroxelLighting.lightBias, LightProjection.near)

    /// How strongly each light shows in fog: x the light grid, y dynamic lights, z the sun; w is the phase
    /// function's anisotropy (``FroxelLighting``).
    public var weights = SIMD4<Float>(
        FroxelLighting.gridWeight, FroxelLighting.lightWeight, FroxelLighting.sunWeight, FroxelLighting.anisotropy)

    /// The light grid's first point in xyz; w is 1 when the world has a light grid.
    public var gridOrigin = SIMD4<Float>.zero

    /// The reciprocal of the light grid's cell size in xyz; w unused.
    public var gridInverseCell = SIMD4<Float>.zero

    /// The light grid's number of points along x, y and z; w unused.
    public var gridSize = SIMD4<UInt32>.zero

    /// x is the number of fogs, y the number of lights; z and w unused.
    public var counts = SIMD4<UInt32>.zero

    /// x is where in its slice each froxel's light is sampled, 0 to 1; y, z and w unused.
    public var jitter = SIMD4<Float>(0.5, 0, 0, 0)

    /// Creates uniforms for a view along +x with no history, sun, grid, fogs or lights.
    public init() {}

    /// Sets the view the grid follows, and the last frame's view to reproject from.
    ///
    /// - Parameters:
    ///   - view: This frame's view.
    ///   - previous: The last frame's view and how much of its light to keep, or `nil` to keep none.
    public mutating func setView(_ view: FroxelView, previous: (view: FroxelView, weight: Float)?) {
        origin = SIMD4(view.origin, FroxelGrid.near)
        forward = SIMD4(view.forward, FroxelGrid.far)
        left = SIMD4(view.left, view.tangents.x)
        up = SIMD4(view.up, view.tangents.y)
        let last = previous?.view ?? view
        previousOrigin = SIMD4(last.origin, previous?.weight ?? 0)
        previousForward = SIMD4(last.forward, 0)
        previousLeft = SIMD4(last.left, last.tangents.x)
        previousUp = SIMD4(last.up, last.tangents.y)
    }
}

/// A fog the froxel volume fills its slices from (`FroxelFog` in `Shaders/ShaderTypes.h`): a map's fog box or the
/// haze.
///
/// ``FroxelVolume`` keeps the world's in a buffer made at map load, the haze last.
///
/// ```swift
/// let fogs = world.fogs.dropFirst().map { FroxelFog(FogVolume(fog: $0)) }
/// ```
public struct FroxelFog: BitwiseCopyable, Equatable, Sendable {
    /// The box's lowest corner in xyz; w is the reciprocal of the distance to opaque.
    public var minimum: SIMD4<Float>

    /// The box's highest corner in xyz; w is 1 when the fog shows its own colour without light, 0 otherwise.
    public var maximum: SIMD4<Float>

    /// The fog's colour in rgb, 0 to 1; w is 1 for a box, 0 for fog everywhere.
    public var colour: SIMD4<Float>

    /// Creates the shader's form of a fog.
    ///
    /// - Parameter volume: The fog; one without bounds fills everything.
    public init(_ volume: FogVolume) {
        let box = volume.bounds
        minimum = SIMD4(box?.minimum ?? .zero, 1 / volume.distanceToOpaque)
        maximum = SIMD4(box?.maximum ?? .zero, volume.glows ? 1 : 0)
        colour = SIMD4(volume.colour, box == nil ? 0 : 1)
    }
}

/// A dynamic light that the froxel volume adds to fog (`FroxelLight` in `Shaders/ShaderTypes.h`).
///
/// ```swift
/// let light = FroxelLight(origin: dlight.origin, radius: dlight.radius, colour: dlight.colour, shadowSlot: 0)
/// ```
public struct FroxelLight: BitwiseCopyable, Equatable, Sendable {
    /// The light's centre in xyz; w is its radius.
    public var origin: SIMD4<Float>

    /// The light's colour in rgb, 0 to 1; w is its slot in the light shadow maps, or -1 without a map.
    public var colour: SIMD4<Float>

    /// Creates a light.
    ///
    /// - Parameters:
    ///   - origin: The light's centre, in world units.
    ///   - radius: The light's radius, in world units.
    ///   - colour: The light's colour, each channel 0 to 1.
    ///   - shadowSlot: The light's slot in the light shadow maps (``LightShadow/slot``), or `nil` without a map.
    public init(origin: SIMD3<Float>, radius: Float, colour: SIMD3<Float>, shadowSlot: Int?) {
        self.origin = SIMD4(origin, radius)
        self.colour = SIMD4(colour, Float(shadowSlot ?? -1))
    }
}
