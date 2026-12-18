// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Commands
public import simd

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

    /// The index in the plan's ``FramePlan/transforms`` of the matrix from the batch's space to clip space;
    /// `nil` for 2D, which uses the screen's matrix.
    public var transform: Int?

    /// The index in the plan's ``FramePlan/views`` of the 3D view the pass belongs to; `nil` for 2D, which
    /// covers the whole screen.
    public var view: Int?

    /// A Boolean value that indicates whether the pass is pulled toward the viewer, for decals
    /// (`polygonOffset`, `r_offsetFactor` and `r_offsetUnits`).
    public var hasPolygonOffset = false

    /// The part of the depth range the pass draws in: all of it, or the near part for an entity with
    /// `RF_DEPTHHACK`, such as the view weapon (`qglDepthRange (0, 0.3)`, `RB_RenderDrawSurfList`).
    public var depthRange = Calibration.DepthRange.full

    /// What the pass does with the stencil: nothing, except for volume shadows.
    public var stencil = StencilUse.none

    /// The slot in the frame's visibility results that records whether any of the pass's pixels passed the
    /// depth test, or `nil` for none; only flares' tests have one.
    public var visibilityQuery: Int?

    /// What the pass's indices draw: filled triangles, except for the debug views.
    public var primitive = DrawPrimitive.triangles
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

    /// The number of flares' depth tests the passes make, each draw that has a ``StageDraw/visibilityQuery``.
    public var flareTests = 0

    /// The matrices from each batch's space to clip space: one for each entity of each 3D view.
    public var transforms: [simd_float4x4] = []

    /// The player's view, which the encoder turns by the mouse movement since the frame took its events, or `nil`
    /// for a frame whose view doesn't follow the mouse or without `r_lateLatch`.
    public var latch: LatchedView?

    /// The clip plane of each of ``transforms``, in the same space as its matrix; (0, 0, 0, 1) outside a portal
    /// view.
    public var clipPlanes: [SIMD4<Float>] = []

    /// The 3D views, in the order their commands came.
    public var views: [PlannedView] = []

    /// The films' frames to copy into their textures, in order.
    public var uploads: [CinematicUpload] = []

    /// The screenshot the frame takes, and the number of the first pass it doesn't see; `nil` for none.
    ///
    /// id kept a screenshot's name in one static buffer, so of two screenshots in a frame only the last one's file
    /// was left; the plan keeps only the last.
    public var screenshot: (request: ScreenshotRequest, beforeDraw: Int)?

    /// A Boolean value that indicates whether the frame is shown (`RC_SWAP_BUFFERS` came).
    public var isShown = false

    /// The batches whose vertices the deform kernel moves before any stage maths, in order.
    public var deforms: [DeformDraw] = []

    /// The sun's map of moving things for this frame, or `nil` when the world has no sun under volumetric fog or the
    /// frame shows no world.
    public var sun: SunFrame?

    /// The index in ``views`` of the view volumetric fog is planned for: the frame's first view of the world that
    /// isn't seen through a portal, under `r_fog 2`; `nil` when the frame has none.
    public var fogView: Int?

    /// The froxel volume's view and lights for ``fogView``, or `nil` when the frame has no volumetric fog.
    public var volume: FroxelFrame?

    /// The lights given shadow maps this frame, brightest first, under volumetric fog.
    public var lightShadows: [LightShadow] = []

    /// The batches of moving things drawn into the frame's shadow maps.
    public var shadowCasters: [ShadowCaster] = []

    /// The views the frame's shadow maps are drawn with, empty when the frame has no shadows.
    ///
    /// The sun's map of moving things is first (the identity without a sun), then the six faces of each of
    /// ``lightShadows``, in order.
    public var shadowViews: [simd_float4x4] = []

    /// The index in ``views`` of the view whose models cast shadow-mapped shadows under `cg_shadows 4`: the
    /// frame's first view of the world that isn't a portal's; `nil` when the frame has none (doc D-22).
    public var modelShadowView: Int?

    /// The model shadows of ``modelShadowView``, nearest the viewer first; each's index is its slot in the maps.
    public var modelShadows: [ModelShadowFrame] = []

    /// The batches drawn into the model shadows' maps.
    public var modelShadowCasters: [ModelShadowCaster] = []

    /// What planning printed: the warnings of sprite batches that aren't whole quads.
    public var notices: [ConsoleNotice] = []

    /// Creates an empty plan.
    public init() {}

    /// Empties the plan, keeping its storage for the next frame.
    mutating func removeAll() {
        vertices.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
        draws.removeAll(keepingCapacity: true)
        transforms.removeAll(keepingCapacity: true)
        clipPlanes.removeAll(keepingCapacity: true)
        views.removeAll(keepingCapacity: true)
        uploads.removeAll(keepingCapacity: true)
        deforms.removeAll(keepingCapacity: true)
        sun = nil
        fogView = nil
        volume = nil
        lightShadows.removeAll(keepingCapacity: true)
        shadowCasters.removeAll(keepingCapacity: true)
        shadowViews.removeAll(keepingCapacity: true)
        modelShadowView = nil
        modelShadows.removeAll(keepingCapacity: true)
        modelShadowCasters.removeAll(keepingCapacity: true)
        notices.removeAll()
        screenshot = nil
        isShown = false
        flareTests = 0
    }
}

/// One batch's vertex deforms for the GPU: which of the plan's vertices, and the deforms that move them.
///
/// The planner makes one for a batch whose material has deforms that move each vertex after any that rebuild
/// quads (`RB_DeformTessGeometry`, `tr_shade_calc.c`); the frame runs the deform kernel over those vertices in
/// place before the stage kernel reads them.
///
/// ```swift
/// for deform in plan.deforms { kernel.dispatch(encoder, vertexCount: deform.vertices.count) }
/// ```
public struct DeformDraw: Sendable {
    /// The batch's vertices in ``FramePlan/vertices``.
    public var vertices: Range<Int>

    /// The deforms, packed for the kernel.
    var program: DeformProgram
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

/// A 3D view of a frame: where on the screen it goes, and how it starts (`RB_BeginDrawingView`, `tr_backend.c`).
///
/// ``FramePlanner`` adds one for each draw-surfaces command. Before the view's first pass the encoder clears
/// the depth inside the viewport, and the colour too when ``clearsColour`` is set; every pass of the view is
/// drawn with the viewport and a scissor of the same rectangle.
///
/// ```swift
/// let first = plan.views.first { $0.firstDraw == drawIndex }
/// ```
public struct PlannedView: Equatable, Sendable {
    /// The viewport in pixels, from the top left of the screen: *x*, *y*, width and height.
    public var viewport: SIMD4<Int>

    /// A Boolean value that indicates whether the colour inside the viewport is cleared to black first, as
    /// `r_fastsky` does for a view of the world.
    public var clearsColour: Bool

    /// The index in ``FramePlan/draws`` of the view's first pass, which is the count of passes before it.
    public var firstDraw: Int

    /// A Boolean value that indicates whether the view is a mirror's, whose faces are culled the other way round.
    public var isMirror = false
}
