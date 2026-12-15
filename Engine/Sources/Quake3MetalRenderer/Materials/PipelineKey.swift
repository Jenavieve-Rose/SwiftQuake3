// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets

/// What makes one material stage's render pipeline differ from another's: its blend, its alpha test and how it
/// combines a second texture.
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

    /// Creates a key.
    ///
    /// - Parameters:
    ///   - sourceBlend: The source factor, `nil` when the stage doesn't blend.
    ///   - destinationBlend: The destination factor, `nil` when the stage doesn't blend.
    ///   - alphaTest: The alpha test, `nil` for none.
    ///   - multitexture: The combination of a second texture, `nil` for one texture.
    public init(
        sourceBlend: BlendFactor? = nil, destinationBlend: BlendFactor? = nil, alphaTest: AlphaTest? = nil,
        multitexture: MultitextureCombine? = nil
    ) {
        self.sourceBlend = sourceBlend
        self.destinationBlend = destinationBlend
        self.alphaTest = alphaTest
        self.multitexture = multitexture
    }

    /// A Boolean value that indicates whether the pipeline blends with what is drawn already.
    ///
    /// Like id's `GL_State`, a stage blends when either factor is set; a missing one is taken as `one` for the
    /// source and `zero` for the destination, which leaves the colour as it is.
    public var blends: Bool { sourceBlend != nil || destinationBlend != nil }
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
