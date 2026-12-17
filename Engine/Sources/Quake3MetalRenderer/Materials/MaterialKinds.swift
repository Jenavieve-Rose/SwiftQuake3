// SPDX-License-Identifier: GPL-2.0-or-later

/// The number of a material in a ``MaterialRegistry`` (`qhandle_t` and `shader_t.index`, `tr_shader.c`).
///
/// Handle 0 is the default material, which ``MaterialRegistry/register(_:)`` also returns for a material that
/// couldn't be made. The game modules pass these numbers to the renderer.
///
/// ```swift
/// let handle = registry.register("gfx/2d/crosshaira")
/// let material = registry[handle]
/// ```
public struct MaterialHandle: RawRepresentable, Hashable, Sendable {
    /// The material's position in the registry, in the order materials were made.
    public let rawValue: Int

    /// Creates a handle from a material's position.
    ///
    /// - Parameter rawValue: The position, 0 for the default material.
    public init(rawValue: Int) { self.rawValue = rawValue }
}

/// The light a material is made for (`lightmapIndex`, `tr_shader.c`).
///
/// id passed these as negative numbers or a lightmap's index. ``MaterialRegistry/find(_:lightmap:mipmapsRawImage:)``
/// makes a different material from the same script for each, and an implicit material, made from an image without a
/// script, follows the kind.
///
/// ```swift
/// let wall = registry.find("textures/base_wall/concrete", lightmap: .index(3), mipmapsRawImage: true)
/// ```
public enum LightmapSelection: Hashable, Sendable {
    /// Pictures drawn on the screen, blended by alpha and without depth (`LIGHTMAP_2D`).
    case twoDimensional

    /// Surfaces lit by the colours of their vertices, such as models the map compiler lit (`LIGHTMAP_BY_VERTEX`).
    case byVertex

    /// Surfaces lit as if their lightmap were white (`LIGHTMAP_WHITEIMAGE`).
    case whiteImage

    /// Surfaces lit by the scene's lights as they are drawn, such as models (`LIGHTMAP_NONE`).
    case none

    /// Surfaces of the map lit by one of its lightmaps.
    case index(Int)

    /// Creates the selection id's number stands for.
    ///
    /// - Parameter rawIndex: -4 to -1 for the kinds, or a lightmap's index.
    public init(rawIndex: Int) {
        switch rawIndex {
        case -4: self = .twoDimensional
        case -3: self = .byVertex
        case -2: self = .whiteImage
        case ..<0: self = .none
        default: self = .index(rawIndex)
        }
    }

    /// The number id used for the selection.
    public var rawIndex: Int {
        switch self {
        case .twoDimensional: -4
        case .byVertex: -3
        case .whiteImage: -2
        case .none: -1
        case .index(let index): index
        }
    }
}

/// The code path id's back end chose for a material (`optimalStageIteratorFunc`, `ComputeStageIteratorFunc`).
///
/// Metal draws every material the same way; the choice is kept because id made it from the material and
/// `r_ignoreFastPath`, and tests compare it.
public enum StageIterator: Hashable, Sendable {
    /// Each stage in turn (`RB_StageIteratorGeneric`).
    case generic

    /// The sky's box and clouds (`RB_StageIteratorSky`).
    case sky

    /// One texture lit by the scene's lights (`RB_StageIteratorVertexLitTexture`).
    case vertexLitTexture

    /// A texture and its lightmap in one pass (`RB_StageIteratorLightmappedMultitexture`).
    case lightmappedMultitexture
}

/// How a stage's second texture goes with its first, when two stages became one (`multitextureEnv`).
public enum MultitextureCombine: Hashable, CaseIterable, Sendable {
    /// The colours are multiplied (`GL_MODULATE`).
    case modulate

    /// The colours are added (`GL_ADD`).
    case add
}

/// How fog is drawn over a material's surfaces (`fogPass_t`, `tr_local.h`).
public enum FogPass: Hashable, Sendable {
    /// No pass of its own: the stages' colours are faded instead (`FP_NONE`).
    case none

    /// A pass over exactly the depth the material left, for opaque surfaces (`FP_EQUAL`).
    case equal

    /// A pass at or in front of what is there, for fog volumes' own surfaces (`FP_LE`).
    case lessOrEqual
}

/// How a blended stage's colour is faded in fog instead of a fog pass (`acff_t`, `tr_local.h`).
public enum FogAdjustment: Hashable, Sendable {
    /// Not faded.
    case none

    /// The colour is faded toward black (`ACFF_MODULATE_RGB`).
    case modulateRGB

    /// Colour and alpha are faded (`ACFF_MODULATE_RGBA`).
    case modulateRGBA

    /// The alpha is faded (`ACFF_MODULATE_ALPHA`).
    case modulateAlpha
}

/// Which pixels a stage draws by the depth that is there already (`GLS_DEPTHFUNC_*`, `GLS_DEPTHTEST_DISABLE`).
public enum DepthTest: Hashable, Sendable {
    /// Pixels at or in front of what is there.
    case lessOrEqual

    /// Pixels at exactly the depth that is there.
    case equal

    /// Every pixel, as for pictures on the screen.
    case disabled
}

/// What a pass's indices draw.
///
/// Every material's pass fills triangles; `r_showtris` outlines them and `r_shownormals` draws lines, as id's
/// `DrawTris` and `DrawNormals` (`tr_shade.c`) did with OpenGL's line modes.
public enum DrawPrimitive: Hashable, Sendable {
    /// Filled triangles, three indices each.
    case triangles

    /// The triangles' edges, three indices each (`GLS_POLYMODE_LINE`).
    case triangleEdges

    /// Lines, two indices each (`GL_LINES`).
    case lines
}

/// What a pass does with the stencil, which only volume shadows use (`tr_shadows.c`).
///
/// A stage of a material leaves the stencil alone. With `r_shadows 2` each shadow volume is drawn twice without
/// colour, adding one where its faces toward the viewer pass the depth test and taking one away where its
/// faces away from the viewer do; then one pass over the view darkens every pixel left non-zero. With
/// `cg_shadows 5` (doc D-23) the volumes are closed and counted where they are hidden instead (z-fail): faces away
/// from the viewer add one and faces toward it take one away where they fail the depth test, with the depth
/// clamped rather than clipped, so the count stays right with the viewer inside a volume.
public enum StencilUse: Hashable, Sendable {
    /// The stencil is neither tested nor written.
    case none

    /// Adds one where the pass's pixels pass the depth test (`GL_INCR`).
    case increment

    /// Takes one away where they pass it (`GL_DECR`).
    case decrement

    /// Draws only where the stencil is not zero (`GL_NOTEQUAL`, 0), writing depth (`RB_ShadowFinish`).
    case shadowed

    /// Adds one where the pass's pixels are hidden: nearer or equal depth already drawn (doc D-23).
    case incrementHidden

    /// Takes one away where they are hidden (doc D-23).
    case decrementHidden

    /// A Boolean value that indicates whether the pass's depth is clamped to the view's range instead of clipped.
    ///
    /// The hidden counts need it: a closed volume reaching past the far plane, or cut by the near plane, would
    /// lose the faces that close it.
    public var clampsDepth: Bool {
        switch self {
        case .incrementHidden, .decrementHidden: true
        case .none, .increment, .decrement, .shadowed: false
        }
    }
}
