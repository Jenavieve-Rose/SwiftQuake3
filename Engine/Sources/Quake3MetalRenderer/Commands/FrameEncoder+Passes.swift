// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Metal
import Quake3Foundation

/// A run of passes drawn in one render pass, and where it lies in the frame.
struct PassRun {
    /// The passes, as a range of ``FramePlan/draws``.
    let draws: Range<Int>

    /// The views cleared in the run, as a range of ``FramePlan/views``.
    let views: Range<Int>

    /// A Boolean value that indicates whether the run starts the frame, so depth is cleared.
    let isFirst: Bool

    /// A Boolean value that indicates whether the run ends the frame, so depth needn't be kept.
    let isLast: Bool
}

extension FrameEncoder {
    /// Looks up every pass's pipeline, depth state, textures, samplers and addresses, into ``resolved``.
    ///
    /// - Parameters:
    ///   - plan: The plan.
    ///   - frame: The slot's buffers, filled.
    ///   - uniforms: The address of 2D's projection.
    ///   - textures: The textures.
    ///   - registry: The textures' entries and filter mode.
    /// - Throws: `EngineError.fatal` when a pass's pipeline wasn't compiled.
    func resolve(
        _ plan: FramePlan, frame: FrameBuffers, uniforms: MTLGPUAddress, textures: TextureCache,
        registry: TextureRegistry
    ) throws(EngineError) {
        resolved.removeAll(keepingCapacity: true)
        var output = 0
        for (number, draw) in plan.draws.enumerated() {
            guard let pipeline = pipelines[draw.key] else {
                throw EngineError.fatal("No pipeline was compiled for \(draw.key)")
            }
            let first = binding(draw.texture0, textures: textures, registry: registry)
            let second = binding(draw.texture1 ?? draw.texture0, textures: textures, registry: registry)
            resolved.append(
                ResolvedDraw(
                    pipeline: pipeline,
                    depthState: pipelines.depthState(
                        writesDepth: draw.writesDepth, test: draw.depthTest, stencil: draw.stencil),
                    textures: (first.texture, second.texture), samplers: (first.sampler, second.sampler),
                    windows: (first.window, second.window),
                    outputs: frame.outputAddress(output), program: frame.programAddress(number),
                    uniforms: draw.transform.map(frame.transformAddress) ?? uniforms,
                    indices: frame.indexAddress(draw.indices.lowerBound), indexCount: draw.indices.count,
                    cullMode: Calibration.cullMode(
                        for: draw.culling, isMirror: draw.view.map { plan.views[$0].isMirror } ?? false),
                    hasPolygonOffset: draw.hasPolygonOffset, view: draw.view,
                    depthRange: draw.depthRange,
                    visibilityOffset: draw.visibilityQuery.map { $0 * MemoryLayout<UInt64>.stride },
                    primitive: draw.primitive, readsVolume: draw.key.readsVolume,
                    receivesModelShadows: draw.key.receivesModelShadows, clampsDepth: draw.stencil.clampsDepth))
            output += draw.vertices.count
        }
    }

    /// Returns the resource IDs of a texture and its sampler and the address of its window, the default
    /// texture's when it has none.
    ///
    /// - Parameters:
    ///   - handle: The texture.
    ///   - textures: The textures.
    ///   - registry: The textures' entries and filter mode.
    /// - Returns: The texture's and the sampler's IDs and the window's address; zero IDs when not even the
    ///   default texture is made.
    private func binding(_ handle: TextureHandle, textures: TextureCache, registry: TextureRegistry)
        -> (texture: MTLResourceID, sampler: MTLResourceID, window: MTLGPUAddress)
    {
        let shown = textures[handle] != nil ? handle : registry.builtIn.defaultTexture
        guard let texture = textures[shown] else {
            return (MTLResourceID(), MTLResourceID(), textures.windowAddress(for: shown))
        }
        let entry =
            registry.entries.indices.contains(handle.rawValue)
            ? registry[handle] : registry[registry.builtIn.defaultTexture]
        return (
            texture.gpuResourceID, textures.sampler(for: entry, mode: registry.textureMode).gpuResourceID,
            textures.windowAddress(for: shown)
        )
    }

    /// Returns a render pass over the frame and depth targets, loading or clearing depth as the run needs.
    ///
    /// With multisampling the pass draws into the targets' samples and resolves them into the other frame texture
    /// as it ends (``RenderTargets/attachColour(to:)``). A run that is the whole frame uses the depth in tile
    /// memory, cleared at the start and thrown away at the end; the runs of a frame broken into several keep
    /// theirs in ``RenderTargets/keptDepth`` from one to the next.
    ///
    /// - Parameters:
    ///   - run: The run.
    ///   - targets: The renderer's targets: the frame, its samples and the depth, whose stencil volume shadows use.
    ///   - visibility: The buffer the flares' depth tests count into, or `nil` for a pass without them.
    /// - Returns: The descriptor.
    static func passDescriptor(
        for run: PassRun, targets: RenderTargets, visibility: (any MTLBuffer)? = nil
    ) -> MTL4RenderPassDescriptor {
        let pass = MTL4RenderPassDescriptor()
        targets.attachColour(to: pass.colorAttachments[0])
        let depth = run.isFirst && run.isLast ? targets.depth : targets.keptDepth
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = run.isFirst ? .clear : .load
        pass.depthAttachment.storeAction = run.isLast ? .dontCare : .store
        pass.depthAttachment.clearDepth = Calibration.clearDepth
        // The stencil shares the depth texture; volume shadows count in it.
        pass.stencilAttachment.texture = depth
        pass.stencilAttachment.loadAction = run.isFirst ? .clear : .load
        pass.stencilAttachment.storeAction = run.isLast ? .dontCare : .store
        pass.stencilAttachment.clearStencil = 0
        // Flares' tests record into the frame slot's results, which the planner zeroed; several passes and
        // pieces add to them.
        pass.visibilityResultBuffer = visibility
        pass.visibilityResultType = .accumulate
        return pass
    }

    /// Records a run of passes as one render pass in the frame's own command buffer.
    ///
    /// - Parameters:
    ///   - run: The run.
    ///   - layout: What the run's passes share.
    ///   - commandBuffer: The frame's command buffer.
    ///   - slot: The frame's slot, whose buffer takes the flares' depth tests.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    func recordRun(
        _ run: PassRun, layout: PassLayout, into commandBuffer: any MTL4CommandBuffer, slot: Int
    ) throws(EngineError) {
        let pass = Self.passDescriptor(
            for: run, targets: renderer.targets, visibility: buffers[slot].visibility)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the frame's passes")
        }
        encoder.label = "Passes"
        if FrameSeed.isNeeded(for: run, views: layout.views, size: renderer.targets.size) {
            seed.encode(into: encoder, targets: renderer.targets)
        }
        ResolvedDraw.record(
            resolved[run.draws], views: run.views, layout: layout, encoder: encoder, arguments: renderArguments)
        encoder.endEncoding()
    }

    /// Records the frame's last run of passes as one render pass split into consecutive pieces, the first in the
    /// frame's own command buffer and each other in a lane, the pieces on several threads at once.
    ///
    /// The pieces' encoders suspend and resume, so the GPU stitches them into the one pass the frame's own
    /// command buffer would have recorded. Work after the run goes to the last lane (``recordTail(main:slot:_:)``).
    ///
    /// - Parameters:
    ///   - run: The run, the frame's last.
    ///   - commandBuffer: The frame's own command buffer, which records the first piece.
    ///   - slot: The frame slot.
    ///   - layout: What the run's passes share.
    /// - Throws: `EngineError.fatal` when a lane couldn't begin its piece; the lanes begun are then counted in
    ///   ``activeLanes`` for ``abandonLanes(slot:)``.
    func recordInLanes(
        _ run: PassRun, into commandBuffer: any MTL4CommandBuffer, slot: Int, layout: PassLayout
    ) throws(EngineError) {
        let count = min(Self.laneCount + 1, run.draws.count / Self.passesPerLane)
        let size = (run.draws.count + count - 1) / count
        let pieces = ParallelStage.ranges(count: run.draws.count, size: size).map {
            ($0.lowerBound + run.draws.lowerBound)..<($0.upperBound + run.draws.lowerBound)
        }
        // A piece clears the views that begin among its passes; the last also those after the frame's last pass.
        let views = pieces.enumerated().map { index, piece in
            let upper =
                index == pieces.count - 1
                ? run.views.upperBound
                : run.views.first { layout.views[$0].firstDraw >= piece.upperBound } ?? run.views.upperBound
            let lower =
                index == 0
                ? run.views.lowerBound
                : run.views.first { layout.views[$0].firstDraw >= piece.lowerBound } ?? run.views.upperBound
            return lower..<max(lower, upper)
        }
        let pass = Self.passDescriptor(
            for: run, targets: renderer.targets, visibility: buffers[slot].visibility)
        // Metal stitches the pieces only when the first command buffer committed holds the first, suspending,
        // piece: that is the frame's own, after its stage maths; the lanes hold the rest.
        var encoders: [any MTL4RenderCommandEncoder] = []
        var tables: [any MTL4ArgumentTable] = [renderArguments]
        tail.begin(slot: slot)
        for index in pieces.indices {
            var buffer = commandBuffer
            if index > 0 {
                let lane = lanes[index - 1]
                lane.begin(slot: slot)
                activeLanes = index
                buffer = lane.buffers[slot]
                tables.append(lane.arguments)
            }
            var options: MTL4RenderEncoderOptions = []
            if index > 0 { options.insert(.resuming) }
            if index < pieces.count - 1 { options.insert(.suspending) }
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass, options: options) else {
                for begun in encoders { begun.endEncoding() }
                throw EngineError.fatal("Couldn't begin piece \(index) of the frame's passes")
            }
            encoder.label = "Passes, piece \(index)"
            encoders.append(encoder)
        }
        // The samples start each pass undefined: the first piece draws the latest picture into them first.
        if FrameSeed.isNeeded(for: run, views: layout.views, size: renderer.targets.size) {
            seed.encode(into: encoders[0], targets: renderer.targets)
        }
        let shared = unsafe LanePieces(encoders: encoders, tables: tables)
        let draws = resolved
        DispatchQueue.concurrentPerform(iterations: pieces.count) { index in
            unsafe ResolvedDraw.record(
                draws[pieces[index]], views: views[index], layout: layout, encoder: shared.encoders[index],
                arguments: shared.tables[index])
        }
        for encoder in encoders { encoder.endEncoding() }
    }

    /// Records work that follows everything recorded so far: into the frame's own command buffer, or into the
    /// tail's once the frame's passes went to lanes.
    ///
    /// ```swift
    /// try recordTail(main: commandBuffer, slot: slot) { buffer throws(EngineError) in
    ///     try encodeReadback(into: buffer)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - main: The frame's own command buffer.
    ///   - slot: The frame slot.
    ///   - body: Records the work into the command buffer it is given.
    /// - Throws: What `body` throws.
    public func recordTail(
        main: any MTL4CommandBuffer, slot: Int, _ body: (any MTL4CommandBuffer) throws(EngineError) -> Void
    ) throws(EngineError) {
        try body(activeLanes > 0 ? tail.buffers[slot] : main)
    }

    /// Records the work that draws into the window's drawable in the slot's presentation command buffer, and
    /// ends it.
    ///
    /// Call it after ``finish(main:slot:submit:)`` has committed the rest of the frame, then commit the buffer it
    /// returns with the drawable's wait and present. The work must start with a queue barrier, as the screen
    /// pass does, since it reads what the frame's committed passes drew.
    ///
    /// ```swift
    /// let buffer = try encoder.recordPresentation(slot: slot) { buffer throws(EngineError) in
    ///     try screenPass.encode(into: buffer, frame: frame, target: target.texture, uniforms: uniforms)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - slot: The frame slot, whose previous frame the GPU has finished.
    ///   - body: Records the work into the command buffer it is given.
    /// - Returns: The presentation command buffer, ended and ready to commit.
    /// - Throws: What `body` throws, after the buffer is ended.
    public func recordPresentation(
        slot: Int, _ body: (any MTL4CommandBuffer) throws(EngineError) -> Void
    ) throws(EngineError) -> any MTL4CommandBuffer {
        presentation.begin(slot: slot)
        let buffer = presentation.buffers[slot]
        defer { buffer.endCommandBuffer() }
        try body(buffer)
        return buffer
    }

    /// Ends the frame's command buffers and hands them to `submit` in the order they must be committed: the
    /// frame's own, then each active lane's, then the tail's.
    ///
    /// - Parameters:
    ///   - main: The frame's own command buffer.
    ///   - slot: The frame slot.
    ///   - submit: Commits the buffers together; called once, before this returns.
    public func finish(
        main: any MTL4CommandBuffer, slot: Int, submit: ([any MTL4CommandBuffer]) -> Void
    ) {
        main.endCommandBuffer()
        let laneBuffers =
            activeLanes > 0 ? lanes.prefix(activeLanes).map { $0.buffers[slot] } + [tail.buffers[slot]] : []
        for buffer in laneBuffers { buffer.endCommandBuffer() }
        submit([main] + laneBuffers)
        activeLanes = 0
    }

    /// Ends the active lanes' command buffers without committing them, after a frame failed.
    ///
    /// - Parameter slot: The frame slot.
    public func abandonLanes(slot: Int) {
        for lane in lanes.prefix(activeLanes) { lane.buffers[slot].endCommandBuffer() }
        if activeLanes > 0 { tail.buffers[slot].endCommandBuffer() }
        activeLanes = 0
    }
}
