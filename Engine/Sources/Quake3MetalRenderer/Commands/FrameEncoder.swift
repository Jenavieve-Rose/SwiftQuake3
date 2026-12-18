// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

/// Records a ``FramePlan`` on the GPU: one compute pass where the stage kernel works out every pass's vertices, a
/// barrier, then one render pass that draws the passes in order into the frame.
///
/// Made once with the renderer. Each frame in flight has its own buffers for the plan's vertices, indices,
/// programs and the kernel's outputs, so a frame never writes what the GPU may still read; the argument tables are
/// shared, because Metal takes a snapshot of one at each dispatch and draw. A plan larger than the buffers stops
/// with an error rather than allocating in the frame loop.
///
/// ```swift
/// let encoder = try FrameEncoder(renderer: renderer, pipelines: pipelines)
/// try renderer.drawFrame(plan, encoder: encoder, textures: cache, registry: registry.textures)
/// ```
public final class FrameEncoder {
    /// The most surface vertices one frame holds.
    static let vertexCapacity = 131_072

    /// The most stage outputs one frame holds: every pass's copy of its batch's vertices.
    static let outputCapacity = 262_144

    /// The most indices one frame holds.
    static let indexCapacity = 393_216

    /// The most passes one frame draws.
    static let drawCapacity = 16_384

    /// The most bytes of films' frames one frame copies: four 512 × 512 frames.
    static let cinematicCapacity = 4 * 512 * 512 * 4

    /// The most matrices one frame's batches use: one for each entity of each 3D view.
    static let transformCapacity = 4_096

    /// The renderer whose device and queue are used.
    let renderer: MetalRenderer

    /// The stage kernel.
    let kernel: StageKernel

    /// The deform kernel, which reads the stage kernel's tables.
    let deforms: DeformKernel

    /// The material pipelines and depth states.
    public let pipelines: MaterialPipelines

    /// Each frame slot's buffers, by slot.
    let buffers: [FrameBuffers]

    /// The kernel's bindings.
    private let computeArguments: any MTL4ArgumentTable

    /// The material passes' bindings when the frame's own command buffer records them.
    let renderArguments: any MTL4ArgumentTable

    /// The pipelines that clear a 3D view's rectangle, for the renderer's number of samples.
    private(set) var viewClear: ViewClear

    /// The pipeline that draws the latest picture into a pass's samples, for the renderer's number of samples.
    private(set) var seed: FrameSeed

    /// The shadow maps of the loaded world under `r_fog 2`, or `nil` when fog isn't volumetric or nothing in the
    /// world gets a map.
    ///
    /// The scene renderer sets it when a world loads (doc D-21); each frame with shadows then draws its maps of
    /// moving things and lights after the stage maths.
    public internal(set) var fogShadows: ShadowMaps?

    /// The latch a frame with a ``FramePlan/latch`` measures its view's turn from as it is copied to the GPU, or
    /// `nil` when no view is turned; the scene renderer sets it (``MetalSceneRenderer/viewLatch``).
    var viewLatch: ViewLatch?

    /// The maps of shadow-mapped model shadows, or `nil` when the loaded world was loaded without `cg_shadows 4`.
    ///
    /// The scene renderer sets it when a world loads (doc D-22); each frame with model shadows then draws their maps
    /// after the stage maths, and its receiving passes read them.
    public internal(set) var modelShadowMaps: ModelShadowMaps?

    /// Volumetric fog's froxel grid for the loaded world, or `nil` when fog isn't volumetric or the world has none.
    public internal(set) var fogVolume: FroxelVolume?

    /// The lanes a long last run of passes is split over when ``isParallel`` is set.
    let lanes: [EncodingLane]

    /// The number of lanes the current frame records in, whose command buffers follow the frame's own; 0 when
    /// the frame's own command buffer holds everything.
    var activeLanes = 0

    /// The command buffers that follow the lanes and record what comes after a split pass.
    ///
    /// Metal drops, without an error, work recorded after a resuming render pass in the same command buffer, so
    /// film uploads and read-backs after a split pass go here instead. The screen pass goes in ``presentation``.
    let tail: EncodingLane

    /// The command buffers that hold only the screen pass, committed on their own once the window's drawable is
    /// in hand.
    ///
    /// The frame's other work goes to the GPU before the renderer asks for a drawable, so the GPU draws the scene
    /// while the drawable is on its way back from the display, and the frame holds the drawable only for the
    /// screen pass that copies the finished picture into it.
    let presentation: EncodingLane

    /// The current frame's passes with their bindings looked up, kept between frames for their storage.
    var resolved: [ResolvedDraw] = []

    /// A Boolean value that indicates whether the frame's last run of passes is recorded in several lanes at
    /// once (`com_parallel 1`) or by the frame's own command buffer alone (`com_parallel 0`); the GPU draws the
    /// same pixels both ways (D-11).
    public var isParallel = true

    /// The most lanes one render pass is split over, besides the frame's own command buffer.
    static let laneCount = 3

    /// The fewest passes each piece records; a shorter run stays in one piece.
    static let passesPerLane = 16

    /// The depth bias of decals' passes: `r_offsetFactor` (per unit of slope) and `r_offsetUnits` (in the depth
    /// buffer's smallest steps), as `glPolygonOffset` took them.
    public var polygonOffset: (factor: Float, units: Float) = (-1, -2)

    /// Makes the kernel, the buffers and the bindings.
    ///
    /// - Parameters:
    ///   - renderer: The renderer.
    ///   - pipelines: The material pipelines, filled as materials are registered.
    /// - Throws: `EngineError.fatal` when something can't be made.
    public init(renderer: MetalRenderer, pipelines: MaterialPipelines) throws(EngineError) {
        self.renderer = renderer
        self.pipelines = pipelines
        kernel = try StageKernel(renderer: renderer)
        deforms = try DeformKernel(renderer: renderer)
        viewClear = try ViewClear(renderer: renderer)
        seed = try FrameSeed(renderer: renderer)
        buffers = try (0..<MetalRenderer.framesInFlight).map { slot throws(EngineError) in
            try FrameBuffers(device: renderer.device, slot: slot)
        }
        do {
            let compute = MTL4ArgumentTableDescriptor()
            compute.maxBufferBindCount = 4
            computeArguments = try renderer.device.makeArgumentTable(descriptor: compute)
            let render = MTL4ArgumentTableDescriptor()
            render.maxBufferBindCount = 6
            render.maxTextureBindCount = 3
            render.maxSamplerStateBindCount = 3
            renderArguments = try renderer.device.makeArgumentTable(descriptor: render)
        } catch {
            throw EngineError.fatal("Couldn't make the frame's argument tables: \(error)")
        }
        lanes = try (0..<Self.laneCount).map { index throws(EngineError) in
            try EncodingLane(device: renderer.device, index: index)
        }
        tail = try EncodingLane(device: renderer.device, index: Self.laneCount)
        presentation = try EncodingLane(device: renderer.device, index: Self.laneCount + 1)
        computeArguments.setAddress(kernel.tables.gpuAddress, index: StageKernel.Binding.tables.rawValue)
        // Films, dynamic lights, beams, the sky box, volume shadows, model shadows and flares' tests are drawn with
        // these whatever materials are registered.
        try pipelines.prepare([
            FramePlanner.rawKey, FramePlanner.lightKeys.additive, FramePlanner.lightKeys.modulated, PipelineKey(),
            FramePlanner.unchangedColourKey, FramePlanner.darkeningKey, FramePlanner.modelShadowKey,
        ])
        renderer.residency.addAllocations(buffers.flatMap(\.allocations) + [kernel.tables])
        renderer.residency.commit()
    }

    /// Records a plan's passes into a frame's command buffer.
    ///
    /// A plan with a ``FramePlan/latch`` first has its view turned by the mouse movement since it took its events
    /// (``viewLatch``), as late as the frame can still change.
    ///
    /// - Parameters:
    ///   - plan: The frame's passes.
    ///   - slot: The frame slot, whose buffers are free.
    ///   - commandBuffer: The frame's command buffer, begun.
    ///   - uniforms: The address of the 2D projection's ``MaterialUniforms``.
    ///   - textures: The textures, by handle.
    ///   - registry: The textures' entries and filter mode, for samplers.
    /// - Throws: `EngineError.fatal` when the plan doesn't fit, a pipeline wasn't compiled, or an encoder can't be
    ///   made.
    func encode(
        _ plan: FramePlan, slot: Int, into commandBuffer: any MTL4CommandBuffer, uniforms: MTLGPUAddress,
        textures: TextureCache, registry: TextureRegistry
    ) throws(EngineError) {
        let frame = buffers[slot]
        let outputCount = plan.draws.reduce(0) { $0 + $1.vertices.count }
        let cinematicBytes = plan.uploads.reduce(0) { $0 + $1.frame.pixels.count }
        guard plan.vertices.count <= Self.vertexCapacity, plan.indices.count <= Self.indexCapacity,
            outputCount <= Self.outputCapacity, plan.draws.count <= Self.drawCapacity,
            plan.deforms.count <= Self.drawCapacity,
            plan.transforms.count <= Self.transformCapacity, cinematicBytes <= Self.cinematicCapacity,
            plan.shadowViews.count <= ShadowMaps.viewCapacity
        else {
            throw EngineError.fatal(
                "A frame passed its limits: \(plan.vertices.count) vertices, \(plan.indices.count) indices, "
                    + "\(outputCount) stage outputs, \(plan.draws.count) passes, \(cinematicBytes) bytes of films")
        }
        var plan = plan
        if let latch = plan.latch, let viewLatch {
            // Late latching: the mouse movement since the frame took its events turns the player's view.
            plan.transforms = latch.turned(
                plan.transforms, by: viewLatch.turn(since: latch.basis, limit: LatchedView.limit))
        }
        frame.fill(plan)
        activeLanes = 0
        let cinematicOffsets = frame.fillCinematics(plan.uploads)
        try resolve(plan, frame: frame, uniforms: uniforms, textures: textures, registry: registry)
        if !plan.draws.isEmpty || !plan.deforms.isEmpty { try encodeStages(plan, frame: frame, into: commandBuffer) }
        if plan.fogView != nil, let fogShadows { try fogShadows.encodeFrame(plan, frame: frame, into: commandBuffer) }
        try fogVolume?.encodeFrame(plan, frame: frame, shadows: fogShadows, into: commandBuffer)
        try modelShadowMaps?.encodeFrame(plan, frame: frame, into: commandBuffer)
        let layout = PassLayout(
            views: plan.views, viewClear: viewClear,
            size: SIMD2(renderer.targets.size.width, renderer.targets.size.height),
            polygonOffset: SIMD2(polygonOffset.factor, polygonOffset.units), tables: kernel.tables.gpuAddress,
            volume: fogVolume?.binding(for: plan, frame: frame),
            modelShadows: modelShadowMaps?.binding(for: plan, frame: frame))
        // The passes run in order, broken wherever a film's frame must reach its texture or the screenshot must
        // read the frame between two of them.
        var drawIndex = 0
        var uploadIndex = 0
        var isFirstPass = true
        var screenshotBreak = plan.screenshot?.beforeDraw
        var nextView = 0
        while true {
            var due: [(CinematicUpload, Int)] = []
            while uploadIndex < plan.uploads.count, plan.uploads[uploadIndex].beforeDraw == drawIndex {
                due.append((plan.uploads[uploadIndex], cinematicOffsets[uploadIndex]))
                uploadIndex += 1
            }
            if !due.isEmpty {
                try recordTail(main: commandBuffer, slot: slot) { buffer throws(EngineError) in
                    try encodeUploads(due, from: frame.cinematics, into: buffer, textures: textures)
                }
            }
            if screenshotBreak == drawIndex {
                try recordTail(main: commandBuffer, slot: slot) { buffer throws(EngineError) in
                    try encodeReadback(into: buffer)
                }
                screenshotBreak = nil
            }
            guard drawIndex < plan.draws.count || nextView < plan.views.count else { break }
            var end = plan.draws.count
            if uploadIndex < plan.uploads.count { end = min(end, plan.uploads[uploadIndex].beforeDraw) }
            if let screenshotBreak { end = min(end, screenshotBreak) }
            let isLast = end == plan.draws.count
            var viewEnd = nextView
            while viewEnd < plan.views.count, isLast || plan.views[viewEnd].firstDraw < end { viewEnd += 1 }
            let run = PassRun(draws: drawIndex..<end, views: nextView..<viewEnd, isFirst: isFirstPass, isLast: isLast)
            if isParallel, isLast, run.draws.count >= 2 * Self.passesPerLane {
                try recordInLanes(run, into: commandBuffer, slot: slot, layout: layout)
            } else {
                try recordRun(run, layout: layout, into: commandBuffer, slot: slot)
            }
            renderer.targets.finishPass()
            nextView = viewEnd
            drawIndex = end
            isFirstPass = false
        }
    }

    /// Makes the view clear's and the seed's pipelines again when the renderer's number of samples has changed
    /// since they were made.
    ///
    /// The scene renderer calls it as a registration begins, after ``MetalRenderer/setSampleCount(_:)``.
    ///
    /// - Throws: `EngineError.fatal` when Metal can't make a pipeline.
    func matchSampleCount() throws(EngineError) {
        guard viewClear.sampleCount != renderer.sampleCount else { return }
        viewClear = try ViewClear(renderer: renderer)
        seed = try FrameSeed(renderer: renderer)
    }

    /// Records the deform kernel for every deformed batch, then the stage kernel for every pass.
    ///
    /// The deforms move the batches' vertices in place; an intra-pass barrier makes the stage kernel wait for them.
    ///
    /// - Parameters:
    ///   - plan: The plan.
    ///   - frame: The slot's buffers, filled.
    ///   - commandBuffer: The command buffer.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    private func encodeStages(
        _ plan: FramePlan, frame: FrameBuffers, into commandBuffer: any MTL4CommandBuffer
    ) throws(EngineError) {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw EngineError.fatal("Couldn't begin the frame's stage maths")
        }
        encoder.label = "Stage maths"
        for (number, deform) in plan.deforms.enumerated() {
            let arguments = computeArguments
            arguments.setAddress(
                frame.vertices.gpuAddress + UInt64(deform.vertices.lowerBound * MemoryLayout<SurfaceVertex>.stride),
                index: DeformKernel.Binding.vertices.rawValue)
            arguments.setAddress(frame.deformAddress(number), index: DeformKernel.Binding.program.rawValue)
            encoder.setArgumentTable(arguments)
            deforms.dispatch(encoder, vertexCount: deform.vertices.count)
        }
        if !plan.deforms.isEmpty {
            encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch, visibilityOptions: .device)
        }
        var output = 0
        for (number, draw) in plan.draws.enumerated() {
            let arguments = computeArguments
            arguments.setAddress(
                frame.vertices.gpuAddress + UInt64(draw.vertices.lowerBound * MemoryLayout<SurfaceVertex>.stride),
                index: StageKernel.Binding.vertices.rawValue)
            arguments.setAddress(frame.programAddress(number), index: StageKernel.Binding.program.rawValue)
            arguments.setAddress(frame.outputAddress(output), index: StageKernel.Binding.outputs.rawValue)
            encoder.setArgumentTable(arguments)
            kernel.dispatch(encoder, vertexCount: draw.vertices.count)
            output += draw.vertices.count
        }
        encoder.endEncoding()
    }
}
