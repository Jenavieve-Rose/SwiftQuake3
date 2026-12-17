// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

/// The maps of shadow-mapped model shadows under `cg_shadows 4` and what draws them (doc D-22).
///
/// One depth array holds two ``ModelShadow/resolution``-texel layers for each of a frame's shadows, at most
/// ``ModelShadow/maximumCount``: layer `2 * slot` holds the shadow's models, `2 * slot + 1` the world's casters
/// inside its box, both along its light (``ModelShadow/mapFromWorld``), 0 nearest the light. Each frame
/// ``encodeFrame(_:frame:into:)`` draws them all in one pass after the stage maths; the receiving pass then reads
/// them (`modelShadowFragment`, bound by ``binding(for:frame:)``).
///
/// The scene renderer makes one when a world loads with `cg_shadows 4` (``FrameEncoder/modelShadowMaps``) and keeps
/// it for later worlds, so its texture, pipelines and states are never made during a frame. The world's casters
/// stay on the GPU (``worldPoints``), as the frame copies only their indexes.
///
/// ```swift
/// let maps = try ModelShadowMaps(renderer: renderer)
/// maps.load(ShadowCasters(world: world, registry: materials))
/// ```
public final class ModelShadowMaps {
    /// The renderer whose device and queue the maps use.
    let renderer: MetalRenderer

    /// The maps: two layers for each shadow.
    public let maps: any MTLTexture

    /// The corners of the loaded world's casters (``ShadowCasters/points``), or `nil` before a world loads.
    private(set) var worldPoints: (any MTLBuffer)?

    /// The depth-only pipelines of the models' layers and the world's.
    let pipelines: (caster: any MTLRenderPipelineState, world: any MTLRenderPipelineState)

    /// Depth tested nearer and written.
    let depthState: any MTLDepthStencilState

    /// The sampler that compares a depth with the maps' texels, linearly between four (`lessEqual`: 1 where the
    /// depth is no farther than the texel).
    let compareSampler: any MTLSamplerState

    /// The table that binds the points or vertices, the model's matrix and the shadows.
    let arguments: any MTL4ArgumentTable

    /// The maps and the world's points, kept resident on the renderer's queue.
    private let residency: any MTLResidencySet

    /// Creates the maps, the pipelines and the states.
    ///
    /// - Parameter renderer: The renderer.
    /// - Throws: `EngineError.fatal` when Metal can't make one of them.
    public init(renderer: MetalRenderer) throws(EngineError) {
        self.renderer = renderer
        let device = renderer.device
        maps = try ShadowMaps.makeMap(
            device, size: ModelShadow.resolution, layers: 2 * ModelShadow.maximumCount, label: "Model shadows")
        pipelines = (
            try ShadowMaps.makePipeline(renderer, vertex: "modelShadowCasterVertex", isLayered: true),
            try ShadowMaps.makePipeline(renderer, vertex: "modelShadowWorldVertex", isLayered: true)
        )
        let depth = MTLDepthStencilDescriptor()
        depth.label = "Model shadow"
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        let sampler = MTLSamplerDescriptor()
        sampler.label = "Model shadow comparison"
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        sampler.compareFunction = .lessEqual
        sampler.supportArgumentBuffers = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth),
            let compareSampler = device.makeSamplerState(descriptor: sampler)
        else { throw EngineError.fatal("Couldn't make the model shadows' states") }
        self.depthState = depthState
        self.compareSampler = compareSampler
        do {
            let table = MTL4ArgumentTableDescriptor()
            table.maxBufferBindCount = 3
            arguments = try device.makeArgumentTable(descriptor: table)
            residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        } catch {
            throw EngineError.fatal("Couldn't set up the model shadows: \(error)")
        }
        residency.addAllocation(maps)
        residency.commit()
        renderer.queue.addResidencySet(residency)
    }

    deinit {
        renderer.queue.removeResidencySet(residency)
    }

    /// Takes a newly loaded world's casters, whose points the world layers are drawn from.
    ///
    /// The scene renderer calls it when a world loads, while the back end is idle.
    ///
    /// - Parameter casters: The world's casters.
    /// - Throws: `EngineError.fatal` when Metal can't make the buffer.
    public func load(_ casters: ShadowCasters) throws(EngineError) {
        if let old = worldPoints { residency.removeAllocation(old) }
        worldPoints = ShadowMaps.makeBuffer(
            renderer.device, casters.points.isEmpty ? [SIMD4<Float>.zero] : casters.points)
        guard let points = worldPoints else { throw EngineError.fatal("Couldn't make the world's shadow casters") }
        residency.addAllocation(points)
        residency.commit()
    }

    /// Encodes a frame's model shadow maps: each shadow's world layer, then its models.
    ///
    /// The pass clears only the layers the frame uses. It goes after the stage maths, because a model's points may
    /// have been moved by a deform, and waits for it.
    ///
    /// ```swift
    /// if !plan.modelShadows.isEmpty { try maps.encodeFrame(plan, frame: buffers, into: commandBuffer) }
    /// ```
    ///
    /// - Parameters:
    ///   - plan: The frame's plan, with its shadows.
    ///   - frame: The frame slot's buffers, filled with the plan.
    ///   - commandBuffer: The frame's command buffer.
    /// - Throws: `EngineError.fatal` when Metal can't begin the pass.
    func encodeFrame(_ plan: FramePlan, frame: FrameBuffers, into commandBuffer: any MTL4CommandBuffer)
        throws(EngineError)
    {
        let count = min(plan.modelShadows.count, ModelShadow.maximumCount)
        guard count > 0, let worldPoints else { return }
        let pass = MTL4RenderPassDescriptor()
        pass.depthAttachment.texture = maps
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1
        pass.renderTargetArrayLength = 2 * count
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the pass of the model shadows")
        }
        encoder.label = "Model shadows"
        encoder.barrier(afterQueueStages: .dispatch, beforeStages: .vertex)
        encoder.setDepthStencilState(depthState)
        // Both sides cast; anything nearer the light than the models' sphere is clipped away.
        encoder.setCullMode(.none)
        let size = Double(ModelShadow.resolution)
        encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: size, height: size, znear: 0, zfar: 1))
        arguments.setAddress(frame.modelShadows.gpuAddress, index: 2)
        encoder.setRenderPipelineState(pipelines.world)
        arguments.setAddress(worldPoints.gpuAddress, index: 0)
        encoder.setArgumentTable(arguments, stages: .vertex)
        for (slot, shadow) in plan.modelShadows.prefix(count).enumerated() where !shadow.worldIndices.isEmpty {
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: shadow.worldIndices.count, indexType: .uint32,
                indexBuffer: frame.indexAddress(shadow.worldIndices.lowerBound),
                indexBufferLength: shadow.worldIndices.count * MemoryLayout<UInt32>.stride, instanceCount: 1,
                baseVertex: 0, baseInstance: 2 * slot + 1)
        }
        encoder.setRenderPipelineState(pipelines.caster)
        let stride = UInt64(MemoryLayout<SurfaceVertex>.stride)
        for entry in plan.modelShadowCasters where entry.slot < count {
            let caster = entry.caster
            arguments.setAddress(frame.vertices.gpuAddress + UInt64(caster.vertices.lowerBound) * stride, index: 0)
            arguments.setAddress(frame.transformAddress(caster.transform), index: 1)
            encoder.setArgumentTable(arguments, stages: .vertex)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: caster.indices.count, indexType: .uint32,
                indexBuffer: frame.indexAddress(caster.indices.lowerBound),
                indexBufferLength: caster.indices.count * MemoryLayout<UInt32>.stride, instanceCount: 1,
                baseVertex: 0, baseInstance: 2 * entry.slot)
        }
        encoder.endEncoding()
    }

    /// Returns what the frame's receiving passes bind, or `nil` when the frame has no model shadows.
    ///
    /// - Parameters:
    ///   - plan: The frame's plan.
    ///   - frame: The slot's buffers, filled with the plan.
    /// - Returns: The address of the shadows, and the maps and their comparing sampler.
    func binding(for plan: FramePlan, frame: FrameBuffers) -> ModelShadowBinding? {
        guard !plan.modelShadows.isEmpty, worldPoints != nil else { return nil }
        return ModelShadowBinding(
            shadows: frame.modelShadows.gpuAddress, maps: maps.gpuResourceID, sampler: compareSampler.gpuResourceID)
    }
}
