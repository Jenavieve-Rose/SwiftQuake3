// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// One vertex of a surface as the back end receives it, before any stage (`tess.xyz`, `tess.normal`,
/// `tess.texCoords` and `tess.vertexColors`, `tr_local.h`).
///
/// The stage maths turn each into a ``StageVertex`` for each stage. The layout, which `SurfaceVertex` in
/// `Shaders/Stage.metal` shares, is 64 bytes: the position at 0, the normal at 16, the surface's texture
/// coordinates at 32, the lightmap's at 40 and the colour at 48; the stride, 64, includes 12 bytes of padding.
///
/// ```swift
/// let corner = SurfaceVertex(position: Vector3(0, 0, 64), normal: Vector3(0, 0, 1), colour: [255, 255, 255, 255])
/// ```
public struct SurfaceVertex: Equatable, BitwiseCopyable, Sendable {
    /// The position in world units, with *w* set to 1.
    public var position: SIMD4<Float>

    /// The normal, of unit length, with *w* 0.
    public var normal: SIMD4<Float>

    /// The surface's texture coordinates.
    public var texture: SIMD2<Float>

    /// The lightmap's texture coordinates.
    public var lightmap: SIMD2<Float>

    /// The colour the map or model gives the vertex: red, green, blue and alpha bytes.
    public var colour: SIMD4<UInt8>

    /// Creates a vertex.
    ///
    /// - Parameters:
    ///   - position: The position in world units.
    ///   - normal: The normal.
    ///   - texture: The surface's texture coordinates.
    ///   - lightmap: The lightmap's texture coordinates.
    ///   - colour: The vertex's colour.
    public init(
        position: Vector3, normal: Vector3, texture: SIMD2<Float> = .zero, lightmap: SIMD2<Float> = .zero,
        colour: SIMD4<UInt8>
    ) {
        self.position = SIMD4(position, 1)
        self.normal = SIMD4(normal, 0)
        self.texture = texture
        self.lightmap = lightmap
        self.colour = colour
    }

    /// The position without *w*.
    public var point: Vector3 { Vector3(position.x, position.y, position.z) }

    /// The normal without *w*.
    public var direction: Vector3 { Vector3(normal.x, normal.y, normal.z) }
}

/// What the entity being drawn gives its stages (`trRefEntity_t`, `tr_local.h`).
///
/// The world is an entity too, with white colour and no light of its own. The light comes from
/// `R_SetupEntityLighting` (`tr_light.c`) for models, in the entity's own space.
///
/// ```swift
/// let entity = StageEntity(colour: [255, 128, 0, 255])
/// ```
public struct StageEntity: Equatable, Sendable {
    /// The colour `rgbGen entity` and `alphaGen entity` take (`shaderRGBA`).
    public var colour: SIMD4<UInt8>

    /// How far `tcMod entityTranslate` moves the image, in images a second (`shaderTexCoord`).
    public var textureScroll: SIMD2<Float>

    /// The light that reaches every side, 0 to 255 each (`ambientLight`).
    public var ambientLight: Vector3

    /// The light from ``lightDirection``, 0 to 255 each (`directedLight`).
    public var directedLight: Vector3

    /// The direction the light comes from, of unit length (`lightDir`).
    public var lightDirection: Vector3

    /// Creates an entity.
    ///
    /// - Parameters:
    ///   - colour: Its colour.
    ///   - textureScroll: How far its images move.
    ///   - ambientLight: The light from every side.
    ///   - directedLight: The light from `lightDirection`.
    ///   - lightDirection: Where that light comes from.
    public init(
        colour: SIMD4<UInt8> = [255, 255, 255, 255], textureScroll: SIMD2<Float> = .zero,
        ambientLight: Vector3 = .zero, directedLight: Vector3 = .zero, lightDirection: Vector3 = Vector3(0, 0, 1)
    ) {
        self.colour = colour
        self.textureScroll = textureScroll
        self.ambientLight = ambientLight
        self.directedLight = directedLight
        self.lightDirection = lightDirection
    }

    /// The ambient light as the colour a vertex facing away takes (`ambientLightInt`, `R_SetupEntityLighting`).
    public var ambientColour: SIMD4<UInt8> {
        SIMD4(
            CConversion.byte(ambientLight.x), CConversion.byte(ambientLight.y), CConversion.byte(ambientLight.z), 255)
    }
}

/// What every stage of one draw shares: the time, the light scale, the viewer, the entity and the fog.
///
/// ```swift
/// let scene = StageScene(time: 2.5, identityLight: 0.5, viewOrigin: eye, entity: StageEntity())
/// ```
public struct StageScene: Equatable, Sendable {
    /// The material's time in seconds (`tess.shaderTime`).
    public var time: Float

    /// The scale that leaves room for overbright light: 1 / 2^`r_overBrightBits` (`tr.identityLight`).
    public var identityLight: Float

    /// The viewer, in the entity's space, for environment maps and highlights (`backEnd.or.viewOrigin`).
    public var viewOrigin: Vector3

    /// The viewer in the world, for portals' fading (`backEnd.viewParms.or.origin`).
    public var worldViewOrigin: Vector3

    /// The entity being drawn.
    public var entity: StageEntity

    /// The fog the batch is in, which fades stages that blend (`tess.fogNum`); `nil` for none.
    public var fog: FogVectors?

    /// Creates a scene.
    ///
    /// - Parameters:
    ///   - time: The material's time in seconds.
    ///   - identityLight: The light scale.
    ///   - viewOrigin: The viewer in the entity's space.
    ///   - worldViewOrigin: The viewer in the world; `viewOrigin` when `nil`.
    ///   - entity: The entity.
    public init(
        time: Float, identityLight: Float, viewOrigin: Vector3, worldViewOrigin: Vector3? = nil,
        entity: StageEntity = StageEntity()
    ) {
        self.time = time
        self.identityLight = identityLight
        self.viewOrigin = viewOrigin
        self.worldViewOrigin = worldViewOrigin ?? viewOrigin
        self.entity = entity
    }

    /// The byte `rgbGen identityLighting` writes: 255 × ``identityLight``, truncated (`tr.identityLightByte`).
    public var identityLightByte: UInt8 { CConversion.byte(255 * identityLight) }
}

/// One vertex of a stage after the stage maths: its colour and the coordinates of both textures
/// (`tess.svars`, `tr_local.h`).
///
/// ```swift
/// let outputs = try StageMaths.compute(stage, of: material, vertices: corners, scene: scene)
/// ```
public struct StageVertex: Equatable, Sendable {
    /// The colour and alpha as bytes.
    public var colour: SIMD4<UInt8> = .zero

    /// The first texture's coordinates.
    public var texture0: SIMD2<Float> = .zero

    /// The second texture's coordinates.
    public var texture1: SIMD2<Float> = .zero

    /// Creates a vertex of zeros, as the capture of id's code starts each stage.
    public init() {}
}
