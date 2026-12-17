// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets

/// What makes one material stage's render pipeline differ from another's: its blend, its alpha test and how it
/// combines a second texture, and whether it fogs each pixel.
///
/// id's back end set these with `GL_State` and `GL_TexEnv` before each pass. In Metal the blend is part of the
/// render pipeline, and the alpha test and the combination are function constants of `materialFragment` in
/// `Shaders/Material.metal`, so each different key is a pipeline. Depth writing and testing are depth-stencil
/// states, and culling and polygon offset are set on the encoder, so they are not part of the key.
///
/// ``MaterialRegistry`` collects the keys of the materials it makes, and ``MaterialPipelines`` compiles them when
/// materials are registered, never when they are drawn.
///
/// ```swift
/// for key in registry.takePendingPipelineKeys() { try pipelines.prepare(key) }
/// ```
public struct PipelineKey: Hashable, Sendable {
    /// The factor the stage's colour is multiplied by, or `nil` when the stage doesn't blend.
    public var sourceBlend: BlendFactor?

    /// The factor the colour already drawn is multiplied by, or `nil` when the stage doesn't blend.
    public var destinationBlend: BlendFactor?

    /// The alpha test that drops fragments, or `nil` for none.
    public var alphaTest: AlphaTest?

    /// How the stage's second texture goes with its first, or `nil` when it has one texture.
    public var multitexture: MultitextureCombine?

    /// What the stage's fragments do with the fog at each pixel (`r_fog` 1 and 2), or `nil` when the stage
    /// draws id's way: faded at its vertices, or not in a fog at all.
    ///
    /// A key with a fog is drawn by `materialFogFragment` instead of `materialFragment`, or by
    /// `materialVolumeFragment` when it ``readsVolume``.
    public var pixelFog: PixelFog?

    /// A Boolean value that indicates whether the fog at each pixel comes from volumetric fog's froxel volume
    /// (`r_fog 2`, doc D-21) instead of the stage's own fog; only with a ``pixelFog``.
    public var readsVolume = false

    /// A Boolean value that indicates whether the pipeline is the pass that darkens world surfaces in shadow-mapped
    /// model shadows (`cg_shadows 4`, doc D-22), drawn by `modelShadowVertex` and `modelShadowFragment`.
    public var receivesModelShadows = false

    /// Creates a key.
    ///
    /// - Parameters:
    ///   - sourceBlend: The source factor, `nil` when the stage doesn't blend.
    ///   - destinationBlend: The destination factor, `nil` when the stage doesn't blend.
    ///   - alphaTest: The alpha test, `nil` for none.
    ///   - multitexture: The combination of a second texture, `nil` for one texture.
    ///   - pixelFog: The fog at each pixel, `nil` for none.
    public init(
        sourceBlend: BlendFactor? = nil, destinationBlend: BlendFactor? = nil, alphaTest: AlphaTest? = nil,
        multitexture: MultitextureCombine? = nil, pixelFog: PixelFog? = nil
    ) {
        self.sourceBlend = sourceBlend
        self.destinationBlend = destinationBlend
        self.alphaTest = alphaTest
        self.multitexture = multitexture
        self.pixelFog = pixelFog
    }

    /// A Boolean value that indicates whether the pipeline blends with what is drawn already.
    ///
    /// Like id's `GL_State`, a stage blends when either factor is set; a missing one is taken as `one` for the
    /// source and `zero` for the destination, which leaves the colour as it is.
    public var blends: Bool { sourceBlend != nil || destinationBlend != nil }

    /// The key of the fog pass with the fog worked out at each pixel: blended by its alpha (`RB_FogPass`,
    /// `GLS_SRCBLEND_SRC_ALPHA | GLS_DSTBLEND_ONE_MINUS_SRC_ALPHA`).
    public static let pixelFogPass = PipelineKey(
        sourceBlend: .sourceAlpha, destinationBlend: .oneMinusSourceAlpha, pixelFog: .pass)

    /// The key of volumetric fog's fog pass: the volume's colour blended by its opacity, as ``pixelFogPass``.
    public static let volumeFogPass: PipelineKey = {
        var key = pixelFogPass
        key.readsVolume = true
        return key
    }()

    /// Returns the key of this key's stage when it reads volumetric fog's froxel volume, or `nil` when the stage
    /// isn't faded by fog (``PixelFog/fade(for:)``).
    ///
    /// ```swift
    /// let fogged = key.volumeVariant  // blend one one: modulateRGB, reading the volume
    /// ```
    public var volumeVariant: PipelineKey? {
        guard pixelFog == nil, let fade = PixelFog.fade(for: self) else { return nil }
        var variant = self
        variant.pixelFog = fade
        variant.readsVolume = true
        return variant
    }
}

extension Material {
    /// The pipeline key of each stage, in drawing order.
    ///
    /// Only the first stage of a material whose first two stages became one has a second texture.
    ///
    /// ```swift
    /// let keys = registry[handle].pipelineKeys
    /// ```
    public var pipelineKeys: [PipelineKey] {
        stages.map { stage in
            PipelineKey(
                sourceBlend: stage.sourceBlend, destinationBlend: stage.destinationBlend, alphaTest: stage.alphaTest,
                multitexture: stage.secondBundle == nil ? nil : multitexture)
        }
    }
}

/// What a stage's fragments do with the fog at each pixel, under per-pixel fog (`r_fog` 1 and 2, doc D-21).
///
/// The first three are id's fades (`ACFF_MODULATE_*`, `ComputeColors`), applied to each pixel's colour before
/// its textures instead of to each vertex's; the last is the fog pass (`RB_FogPass`). The raw value is the
/// fragment stage's `materialFog` function constant and the stage program's ``StageProgram/fogKind``.
///
/// ```swift
/// let key = PipelineKey(sourceBlend: .one, destinationBlend: .one, pixelFog: .modulateRGB)
/// ```
public enum PixelFog: UInt32, Hashable, Sendable {
    /// The colour is faded toward black.
    case modulateRGB = 1

    /// Colour and alpha are faded.
    case modulateRGBA = 2

    /// The alpha is faded.
    case modulateAlpha = 3

    /// The fog pass: the fog's colour, its alpha the fog's density.
    case pass = 4

    /// Creates the per-pixel fade of a stage's fog adjustment, or `nil` for none.
    ///
    /// - Parameter adjustment: The stage's fog adjustment.
    public init?(_ adjustment: FogAdjustment) {
        switch adjustment {
        case .none: return nil
        case .modulateRGB: self = .modulateRGB
        case .modulateRGBA: self = .modulateRGBA
        case .modulateAlpha: self = .modulateAlpha
        }
    }

    /// Returns the per-pixel fade a key's blend gets when its stage fades in fog; `nil` when no stage with that
    /// blend does.
    ///
    /// A stage fades only when it and its material's first stage blend, and then by its own blend alone
    /// (`FinishShader`, `tr_shader.c`), so ``MaterialPipelines`` compiles this variant beside every key it
    /// could belong to.
    ///
    /// - Parameter key: The key.
    /// - Returns: The fade, or `nil`.
    static func fade(for key: PipelineKey) -> PixelFog? {
        switch (key.sourceBlend, key.destinationBlend) {
        case (.one, .one), (.zero, .oneMinusSourceColour): .modulateRGB
        case (.sourceAlpha, .oneMinusSourceAlpha): .modulateAlpha
        case (.one, .oneMinusSourceAlpha): .modulateRGBA
        default: nil
        }
    }
}
