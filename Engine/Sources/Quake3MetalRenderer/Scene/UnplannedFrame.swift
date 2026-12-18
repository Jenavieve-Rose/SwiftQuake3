// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_backend.c` (`RB_RenderThread`,
// `RB_ExecuteRenderCommands`) and `tr_init.c` (`R_SyncRenderThread`).
import Quake3Commands
public import Quake3FileSystem
import Quake3Foundation

/// A frame whose render commands the render thread plans before drawing them (`r_smp 1`).
///
/// id's render thread ran the back end's whole command list, 2D pictures and the sorted surfaces alike, while the
/// game built the next frame. ``MetalSceneRenderer`` does the same when it is pipelined and no material plays a
/// film: it moves its ``FramePlanner`` into one of these with the frame's commands, and the ``RenderBackEnd``
/// reads the flare results, plans, draws, and gives the planner back in a ``PlannedFrame``. A film's frame is
/// decoded by the client, which the render thread can't reach, so frames with films are still planned on the
/// client's actor.
///
/// The renderer, the encoder and the texture cache aren't `Sendable`. As for ``BackEndFrame``, the scene renderer
/// promises not to touch them, or its planner, until ``RenderBackEnd/wait()`` says the frame is done.
///
/// ```swift
/// let frame = unsafe UnplannedFrame(
///     renderer: renderer, encoder: encoder, cache: cache, registry: materials.textures, files: assets.files,
///     planner: planner, commands: commands.takeCommands(), measuresImages: worldSettings.speeds == 1)
/// unsafe backEnd.start(frame)
/// ```
@unsafe
struct UnplannedFrame: @unsafe @unchecked Sendable {
    /// The device's renderer, which reads the flare results and encodes and submits the frame.
    let renderer: MetalRenderer

    /// The frame encoder.
    let encoder: FrameEncoder

    /// The textures the frame samples.
    let cache: TextureCache

    /// The textures' entries and filter mode, as the frame was built.
    let registry: TextureRegistry

    /// Where a screenshot the frame takes is written.
    let files: GameFileSystem

    /// The scene renderer's planner, with the frame's surfaces, polygons, world and settings already set.
    let planner: FramePlanner

    /// The frame's render commands, in the order the client issued them.
    let commands: [RenderCommand]

    /// A Boolean value that indicates whether the frame's texture bytes are counted for `r_speeds 1`.
    let measuresImages: Bool

    /// Reads the last frame's flare results, plans the frame, draws it, and returns the planner as it is after.
    ///
    /// The result matches what the scene renderer keeps when it plans on its own actor: after a failure in the
    /// flare results or the planning, the planner as it was before; after a failure in drawing, the planner and
    /// notices of the plan. Either way the frame's surfaces and polygons are let go.
    ///
    /// - Returns: The planner, the plan's notices, its texture bytes when ``measuresImages`` is set, and the
    ///   error that stopped the frame, if any.
    func planAndDraw() -> PlannedFrame {
        var kept = unsafe planner
        kept.drawSurfaces = []
        kept.polygons = []
        var notices: [ConsoleNotice] = []
        var imageBytes: Int?
        do throws(EngineError) {
            var working = unsafe planner
            working.flareResults = try unsafe renderer.flareResults(count: working.pendingFlareTests, encoder: encoder)
            let plan = try working.plan(unsafe commands)
            working.drawSurfaces = []
            working.polygons = []
            kept = working
            notices = plan.notices
            if unsafe measuresImages { imageBytes = MetalSceneRenderer.imageBytes(of: plan, registry: unsafe registry) }
            let frame = unsafe BackEndFrame(
                renderer: renderer, encoder: encoder, cache: cache, plan: plan, registry: registry, files: files)
            try unsafe frame.draw()
        } catch {
            return unsafe PlannedFrame(planner: kept, notices: notices, imageBytes: imageBytes, error: error)
        }
        return unsafe PlannedFrame(planner: kept, notices: notices, imageBytes: imageBytes, error: nil)
    }
}

/// What the render thread hands back after planning and drawing an ``UnplannedFrame``.
///
/// ``RenderBackEnd`` keeps it until the scene renderer waits for the frame; the scene renderer then takes its
/// planner back and adds the notices, so they reach the console a frame later than without the pipeline, as
/// they did with id's render thread.
///
/// ```swift
/// if let planned = unsafe backEnd.takePlanned() { planner = unsafe planned.planner }
/// ```
@unsafe
struct PlannedFrame: @unsafe @unchecked Sendable {
    /// The planner, with the state it carries to the next frame (flare tests, speeds, cloud tables).
    let planner: FramePlanner

    /// The notices the plan printed.
    let notices: [ConsoleNotice]

    /// The bytes of the textures the frame used, for `r_speeds 1`, or `nil` when they weren't counted.
    let imageBytes: Int?

    /// The error that stopped the frame, or `nil` when it was drawn.
    let error: EngineError?
}
