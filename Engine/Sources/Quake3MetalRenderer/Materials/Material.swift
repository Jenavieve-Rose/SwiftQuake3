// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
import Quake3Foundation

/// The textures a stage samples, and where they lie on the surface (`textureBundle_t`, `tr_local.h`).
///
/// A stage has one, and a second when two stages became one (``CompiledStage/secondBundle``).
///
/// ```swift
/// let texture = bundle.textures[Int(time * bundle.imagesPerSecond) % bundle.textures.count]
/// ```
public struct TextureBundle: Equatable, Sendable {
    /// The textures: one, the frames of an animation, or none in a stage that went wrong.
    public internal(set) var textures: [TextureHandle] = []

    /// The frames of an animation shown in a second.
    public internal(set) var imagesPerSecond: Float = 0

    /// A Boolean value that indicates whether the texture is the surface's lightmap.
    public internal(set) var isLightmap = false

    /// A Boolean value that indicates whether a film plays in the texture.
    public internal(set) var isVideo = false

    /// Where the texture lies on the surface, or `nil` where id left `TCGEN_BAD`.
    public internal(set) var coordinates: TextureCoordinates?

    /// The movements of the texture, in the order they apply.
    public internal(set) var modifiers: [TextureModifier] = []
}

/// A layer of a material as the GPU draws it (`shaderStage_t` after `FinishShader`, `tr_shader.c`).
///
/// ``MaterialRegistry`` makes these from a script's stages, or from an image for a material without a script.
/// Blending, depth and alpha test are what id packed into `stateBits`.
///
/// ```swift
/// for stage in material.stages { encode(stage, key: PipelineKey(stage: stage)) }
/// ```
public struct CompiledStage: Equatable, Sendable {
    /// The textures sampled first.
    public internal(set) var bundle = TextureBundle()

    /// The textures of a stage that was folded into this one, or `nil`.
    public internal(set) var secondBundle: TextureBundle?

    /// What the texture's colour is multiplied by, or `nil` where id left `CGEN_BAD`.
    public internal(set) var colour: ColourSource?

    /// What the texture's alpha is multiplied by.
    public internal(set) var alpha = AlphaSource.identity

    /// What the stage's colour is multiplied by when it is blended, or `nil`.
    public internal(set) var sourceBlend: BlendFactor?

    /// What the colour that is there already is multiplied by, or `nil`.
    public internal(set) var destinationBlend: BlendFactor?

    /// A Boolean value that indicates whether the stage writes depth.
    public internal(set) var writesDepth = false

    /// Which pixels the stage draws by depth.
    public internal(set) var depthTest = DepthTest.lessOrEqual

    /// Which pixels the stage draws by alpha, or `nil` for all.
    public internal(set) var alphaTest: AlphaTest?

    /// A Boolean value that indicates whether `r_detailtextures` can turn the stage off.
    public internal(set) var isDetail = false

    /// How the stage's colour fades in fog.
    public internal(set) var fogAdjustment = FogAdjustment.none

    /// A Boolean value that indicates whether the stage blends with what is there.
    var blends: Bool { sourceBlend != nil || destinationBlend != nil }
}

/// The sky box of a material, with its textures found (`skyParms_t`, `tr_local.h`).
public struct SkyTextures: Equatable, Sendable {
    /// The height of the clouds' dome, in world units.
    public let cloudHeight: Float

    /// The far box's six sides, right, back, left, front, up and down, or none.
    public let outerBox: [TextureHandle]

    /// The near box's six sides, in the same order, or none.
    public let innerBox: [TextureHandle]
}

/// A material made ready to draw (`shader_t`, `tr_local.h`).
///
/// ``MaterialRegistry`` makes one the first time a name is asked for with a ``LightmapSelection``: from the
/// script of that name (``MaterialDefinition``), or from an image of that name, or as a default material when there
/// is neither. ``stages`` are what `FinishShader` left: defaults filled in, two stages folded into one where a
/// second texture unit could draw them, and a sort order worked out.
///
/// ```swift
/// let material = registry[registry.find("textures/base_wall/glass01", lightmap: .index(0), mipmapsRawImage: true)]
/// if material.sort > MaterialSort.opaque { drawLater(material) }
/// ```
public struct Material: Equatable, Sendable {
    /// The material's handle.
    public let handle: MaterialHandle

    /// The name, without the extension.
    public let name: String

    /// The light the material was made for; ``LightmapSelection/none`` when a script for a lightmap has no
    /// lightmap stage.
    public internal(set) var lightmap: LightmapSelection

    /// A Boolean value that indicates whether neither a usable script nor an image was found
    /// (`defaultShader`).
    public internal(set) var isDefault = false

    /// A Boolean value that indicates whether a script defined the material and was read to its end
    /// (`explicitlyDefined`).
    public internal(set) var isExplicit = false

    /// Where the material comes in the order of drawing (``MaterialSort``); lower is drawn first.
    public internal(set) var sort: Float = 0

    /// The material's position among all materials ordered by ``sort``, kept as materials are added
    /// (`sortedIndex`).
    public internal(set) var sortedIndex = 0

    /// Which faces are hidden.
    public internal(set) var culling = MaterialDefinition.Culling.back

    /// A Boolean value that indicates whether depth is pushed toward the viewer, for decals.
    public internal(set) var hasPolygonOffset = false

    /// The number of stages id counted, which can be more than ``stages`` holds after a stage without an image.
    public internal(set) var unfoggedPassCount = 0

    /// How the second bundle of the first stage combines, or `nil` when no stages were folded.
    public internal(set) var multitexture: MultitextureCombine?

    /// How fog is drawn over the material.
    public internal(set) var fogPass = FogPass.none

    /// The code path id's back end chose.
    public internal(set) var iterator = StageIterator.generic

    /// The vertex movements, in order.
    public internal(set) var deforms: [MaterialDeform] = []

    /// The flags the game reads for surfaces of this material.
    public internal(set) var surfaceFlags: SurfaceFlags = []

    /// The flags of what the material's brushes are made of.
    public internal(set) var contentFlags: ContentFlags = []

    /// The distance at which a portal's view fades out.
    public internal(set) var portalRange: Float = 0

    /// The time in seconds at which the material's animation stops, or 0.
    public internal(set) var clampTime: Float = 0

    /// A Boolean value that indicates whether surfaces of several entities can be drawn together.
    public internal(set) var isEntityMergeable = false

    /// The sky box, or `nil` when the material isn't a sky.
    public internal(set) var sky: SkyTextures?

    /// The fog, or `nil`.
    public internal(set) var fog: MaterialFog?

    /// The sun the material's script gives with `q3map_sun`, or `nil` when it gives none.
    ///
    /// Only sky materials give one in the retail scripts. id's renderer kept the last one parsed in `tr.sunLight`
    /// and `tr.sunDirection`; ``SunSetup/sun(of:registry:)`` takes the world's from its sky instead.
    public internal(set) var sun: MaterialSun?

    /// The stages to draw, in order.
    public internal(set) var stages: [CompiledStage] = []

    /// The seconds subtracted from the time when the material is drawn, set by ``MaterialRegistry/remap(_:to:timeOffset:)``.
    public internal(set) var timeOffset: Float = 0

    /// The material drawn in this one's place, or `nil`.
    public internal(set) var remapped: MaterialHandle?
}

extension MaterialSort {
    /// Where fog volumes are drawn, and materials with no stages (`SS_FOG`).
    public static let fog: Float = 7

    /// Where blended materials are drawn unless they say otherwise (`SS_BLEND0`).
    public static let blend: Float = 9

    /// Where stencil shadows are drawn (`SS_STENCIL_SHADOW`).
    public static let stencilShadow: Float = 14
}
