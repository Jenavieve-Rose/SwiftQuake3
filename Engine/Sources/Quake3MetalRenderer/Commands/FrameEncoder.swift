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
    static let vertexCapacity = 32_768

    /// The most stage outputs one frame holds: every pass's copy of its batch's vertices.
    static let outputCapacity = 65_536

    /// The most indices one frame holds.
    static let indexCapacity = 49_152

    /// The most passes one frame draws.
    static let drawCapacity = 4_096

    /// The most bytes of films' frames one frame copies: four 512 × 512 frames.
    static let cinematicCapacity = 4 * 512 * 512 * 4

    /// The renderer whose device and queue are used.
    let renderer: MetalRenderer

    /// The stage kernel.
    let kernel: StageKernel

    /// The material pipelines and depth states.
    public let pipelines: MaterialPipelines

    /// Each frame slot's buffers, by slot.
    private let buffers: [FrameBuffers]

    /// The kernel's bindings.
    private let computeArguments: any MTL4ArgumentTable

    /// The material passes' bindings.
    private let renderArguments: any MTL4ArgumentTable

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
        buffers = try (0..<MetalRenderer.framesInFlight).map { slot throws(EngineError) in
            try FrameBuffers(device: renderer.device, slot: slot)
        }
        do {
            let compute = MTL4ArgumentTableDescriptor()
            compute.maxBufferBindCount = 4
            computeArguments = try renderer.device.makeArgumentTable(descriptor: compute)
            let render = MTL4ArgumentTableDescriptor()
            render.maxBufferBindCount = 2
            render.maxTextureBindCount = 2
            render.maxSamplerStateBindCount = 2
            renderArguments = try renderer.device.makeArgumentTable(descriptor: render)
        } catch {
            throw EngineError.fatal("Couldn't make the frame's argument tables: \(error)")
        }
        computeArguments.setAddress(kernel.tables.gpuAddress, index: StageKernel.Binding.tables.rawValue)
        // A film's frame is drawn with 2D's blend whatever materials are registered.
        try pipelines.prepare([FramePlanner.rawKey])
        renderer.residency.addAllocations(buffers.flatMap(\.allocations) + [kernel.tables])
        renderer.residency.commit()
    }

    /// Records a plan's passes into a frame's command buffer.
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
            cinematicBytes <= Self.cinematicCapacity
        else {
            throw EngineError.fatal(
                "A frame passed its limits: \(plan.vertices.count) vertices, \(plan.indices.count) indices, "
                    + "\(outputCount) stage outputs, \(plan.draws.count) passes, \(cinematicBytes) bytes of films")
        }
        frame.fill(plan)
        let cinematicOffsets = frame.fillCinematics(plan.uploads)
        if !plan.draws.isEmpty { try encodeStages(plan, frame: frame, into: commandBuffer) }
        // The passes run in order, broken wherever a film's frame must reach its texture or the screenshot must
        // read the frame between two of them.
        var drawIndex = 0
        var uploadIndex = 0
        var output = 0
        var isFirstPass = true
        var screenshotBreak = plan.screenshot?.beforeDraw
        while true {
            var due: [(CinematicUpload, Int)] = []
            while uploadIndex < plan.uploads.count, plan.uploads[uploadIndex].beforeDraw == drawIndex {
                due.append((plan.uploads[uploadIndex], cinematicOffsets[uploadIndex]))
                uploadIndex += 1
            }
            if !due.isEmpty { try encodeUploads(due, from: frame.cinematics, into: commandBuffer, textures: textures) }
            if screenshotBreak == drawIndex {
                try encodeReadback(into: commandBuffer)
                screenshotBreak = nil
            }
            guard drawIndex < plan.draws.count else { break }
            var end = plan.draws.count
            if uploadIndex < plan.uploads.count { end = min(end, plan.uploads[uploadIndex].beforeDraw) }
            if let screenshotBreak { end = min(end, screenshotBreak) }
            let passes = PassRange(
                draws: drawIndex..<end, firstOutput: output, isFirst: isFirstPass, isLast: end == plan.draws.count)
            try encodePasses(
                plan, passes, frame: frame, into: commandBuffer, uniforms: uniforms, textures: textures,
                registry: registry)
            output += plan.draws[drawIndex..<end].reduce(0) { $0 + $1.vertices.count }
            drawIndex = end
            isFirstPass = false
        }
    }

    /// A run of passes drawn in one render pass, and where it lies in the frame.
    private struct PassRange {
        /// The passes, as a range of ``FramePlan/draws``.
        let draws: Range<Int>

        /// The kernel's output for the first pass, counted over every pass of the frame.
        let firstOutput: Int

        /// A Boolean value that indicates whether the run starts the frame, so depth is cleared.
        let isFirst: Bool

        /// A Boolean value that indicates whether the run ends the frame, so depth needn't be kept.
        let isLast: Bool
    }

    /// Records the stage kernel for every pass.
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

    /// Records a render pass that draws a run of the plan's passes into the frame.
    ///
    /// - Parameters:
    ///   - plan: The plan.
    ///   - passes: The run.
    ///   - frame: The slot's buffers, filled.
    ///   - commandBuffer: The command buffer.
    ///   - uniforms: The address of the projection.
    ///   - textures: The textures.
    ///   - registry: The textures' entries and filter mode.
    /// - Throws: `EngineError.fatal` when a pipeline is missing or the encoder can't be made.
    private func encodePasses(
        _ plan: FramePlan, _ passes: PassRange, frame: FrameBuffers, into commandBuffer: any MTL4CommandBuffer,
        uniforms: MTLGPUAddress,
        textures: TextureCache, registry: TextureRegistry
    ) throws(EngineError) {
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = renderer.targets.frame
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = renderer.targets.depth
        pass.depthAttachment.loadAction = passes.isFirst ? .clear : .load
        pass.depthAttachment.storeAction = passes.isLast ? .dontCare : .store
        pass.depthAttachment.clearDepth = Calibration.clearDepth
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the frame's passes")
        }
        encoder.label = "Passes"
        // The stage kernel's outputs are read as vertices, and films' frames as texels.
        encoder.barrier(afterQueueStages: [.dispatch, .blit], beforeStages: [.vertex, .fragment])
        encoder.setFrontFacing(Calibration.frontFacing)
        let arguments = renderArguments
        arguments.setAddress(uniforms, index: 1)
        var output = passes.firstOutput
        for draw in plan.draws[passes.draws] {
            guard let pipeline = pipelines[draw.key] else {
                encoder.endEncoding()
                throw EngineError.fatal("No pipeline was compiled for \(draw.key)")
            }
            arguments.setAddress(frame.outputAddress(output), index: 0)
            bind(draw.texture0, at: 0, in: arguments, textures: textures, registry: registry)
            bind(draw.texture1 ?? draw.texture0, at: 1, in: arguments, textures: textures, registry: registry)
            encoder.setArgumentTable(arguments, stages: [.vertex, .fragment])
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(pipelines.depthState(writesDepth: draw.writesDepth, test: draw.depthTest))
            encoder.setCullMode(Calibration.cullMode(for: draw.culling, isMirror: false))
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: draw.indices.count, indexType: .uint32,
                indexBuffer: frame.indexAddress(draw.indices.lowerBound),
                indexBufferLength: draw.indices.count * MemoryLayout<UInt32>.stride)
            output += draw.vertices.count
        }
        encoder.endEncoding()
    }

    /// Binds a texture and its sampler.
    ///
    /// - Parameters:
    ///   - handle: The texture.
    ///   - index: The texture and sampler slot.
    ///   - arguments: The table.
    ///   - textures: The textures.
    ///   - registry: The textures' entries and filter mode.
    private func bind(
        _ handle: TextureHandle, at index: Int, in arguments: any MTL4ArgumentTable, textures: TextureCache,
        registry: TextureRegistry
    ) {
        let found = textures[handle] ?? textures[registry.builtIn.defaultTexture]
        guard let texture = found else { return }
        let entry =
            registry.entries.indices.contains(handle.rawValue)
            ? registry[handle] : registry[registry.builtIn.defaultTexture]
        arguments.setTexture(texture.gpuResourceID, index: index)
        arguments.setSamplerState(textures.sampler(for: entry, mode: registry.textureMode).gpuResourceID, index: index)
    }
}
