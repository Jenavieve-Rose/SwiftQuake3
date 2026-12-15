// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets

/// One stage of one batch, ready for the GPU: the stage maths' program, what to draw and how.
///
/// ``FramePlanner`` makes these as id's `RB_StageIteratorGeneric` (`tr_shade.c`) drew passes: one for each stage of
/// a batch's material, in order. The stage kernel turns the batch's vertices into this stage's colours and
/// coordinates, then the pass is drawn with ``key``'s pipeline and the depth state.
///
/// ```swift
/// for draw in plan.draws { encode(draw, vertices: plan.vertices[draw.vertices]) }
/// ```
public struct StageDraw: Sendable {
    /// The material drawn, after any remapping.
    public var material: MaterialHandle

    /// The stage's number in the material.
    public var stage: Int

    /// The stage maths' program for this pass.
    public var program: StageProgram

    /// The pipeline: blend, alpha test and second texture.
    public var key: PipelineKey

    /// A Boolean value that indicates whether the pass writes depth.
    public var writesDepth: Bool

    /// The depth test.
    public var depthTest: DepthTest

    /// Which faces are dropped.
    public var culling: MaterialDefinition.Culling

    /// The first texture: the bundle's image, or this moment's frame of its animation.
    public var texture0: TextureHandle

    /// The second texture, when two stages became one.
    public var texture1: TextureHandle?

    /// The cinematic whose next frame goes into ``texture0`` first, by its number, or `nil`.
    public var film: Int?

    /// The batch's vertices, as a range of ``FramePlan/vertices``.
    public var vertices: Range<Int>

    /// The batch's indices, as a range of ``FramePlan/indices``; each counts from the batch's first vertex.
    public var indices: Range<Int>
}

/// Everything one frame draws, worked out on the CPU from its command list.
///
/// ```swift
/// var planner = FramePlanner(registry: registry, identityLight: 1, milliseconds: { clock.now })
/// let plan = try planner.plan(list.takeCommands())
/// ```
public struct FramePlan: Sendable {
    /// Every batch's vertices, batch after batch (`tess.xyz` and its neighbours).
    public var vertices: [SurfaceVertex] = []

    /// Every batch's triangles, three indices each, counted from the batch's first vertex (`tess.indexes`).
    public var indices: [UInt32] = []

    /// The passes, in drawing order.
    public var draws: [StageDraw] = []

    /// The films' frames to copy into their textures, in order.
    public var uploads: [CinematicUpload] = []

    /// The screenshot the frame takes, and the number of the first pass it doesn't see; `nil` for none.
    ///
    /// id kept a screenshot's name in one static buffer, so of two screenshots in a frame only the last one's file
    /// was left; the plan keeps only the last.
    public var screenshot: (request: ScreenshotRequest, beforeDraw: Int)?

    /// A Boolean value that indicates whether the frame is shown (`RC_SWAP_BUFFERS` came).
    public var isShown = false

    /// Creates an empty plan.
    public init() {}
}

/// A film's frame to copy into its texture before a pass of the frame.
///
/// ```swift
/// for upload in plan.uploads where upload.beforeDraw == index { copy(upload) }
/// ```
public struct CinematicUpload: Sendable {
    /// The film's `*scratch` texture.
    public var texture: TextureHandle

    /// The frame.
    public var frame: CinematicFrame

    /// The number of the first pass that sees the new texels, or the count of ``FramePlan/draws`` when no pass
    /// follows.
    public var beforeDraw: Int
}
