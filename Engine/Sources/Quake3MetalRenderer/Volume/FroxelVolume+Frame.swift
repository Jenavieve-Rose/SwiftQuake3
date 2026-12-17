// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import simd

extension FroxelVolume {
    /// Records the frame's froxel grid: `froxelInject`, then `froxelIntegrate` into ``integrated``.
    ///
    /// The frame's uniforms are written into its buffers first: the view, the last frame's view to reproject from,
    /// the sun and its maps, the light grid, the counts and the jitter. The kernels wait for the shadow maps drawn
    /// before them. A plan without a volume records nothing and forgets the last view.
    ///
    /// ```swift
    /// if let fogVolume { try fogVolume.encodeFrame(plan, frame: frame, shadows: fogShadows, into: commandBuffer) }
    /// ```
    ///
    /// - Parameters:
    ///   - plan: The frame's plan.
    ///   - frame: The slot's buffers, filled.
    ///   - shadows: The world's shadow maps, drawn earlier in the frame, or `nil` without them.
    ///   - commandBuffer: The frame's command buffer.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    func encodeFrame(
        _ plan: FramePlan, frame: FrameBuffers, shadows: ShadowMaps?, into commandBuffer: any MTL4CommandBuffer
    ) throws(EngineError) {
        guard let volume = plan.volume, let fogs, let grid else {
            forgetView()
            return
        }
        let uniforms = makeUniforms(volume, plan: plan, shadows: shadows)
        FrameBuffers.copy([uniforms], into: frame.froxelUniforms)
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw EngineError.fatal("Couldn't begin the fog volume")
        }
        encoder.label = "Fog volume"
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .dispatch, visibilityOptions: .device)
        arguments.setAddress(frame.froxelUniforms.gpuAddress, index: 0)
        arguments.setAddress(fogs.gpuAddress, index: 1)
        arguments.setAddress(frame.froxelLights.gpuAddress, index: 2)
        arguments.setAddress(grid.gpuAddress, index: 3)
        arguments.setAddress(frame.shadowViews.gpuAddress, index: 4)
        arguments.setTexture(injected[1 - currentGrid].gpuResourceID, index: 0)
        arguments.setTexture((shadows?.worldMap ?? placeholderMap).gpuResourceID, index: 1)
        arguments.setTexture((shadows?.movingMap ?? placeholderMap).gpuResourceID, index: 2)
        arguments.setTexture((shadows?.lightMaps ?? placeholderLayers).gpuResourceID, index: 3)
        arguments.setTexture(injected[currentGrid].gpuResourceID, index: 4)
        encoder.setArgumentTable(arguments)
        encoder.setComputePipelineState(pipelines.inject)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: FroxelGrid.width, height: FroxelGrid.height, depth: FroxelGrid.depth),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch, visibilityOptions: .device)
        arguments.setTexture(injected[currentGrid].gpuResourceID, index: 0)
        arguments.setTexture(integrated.gpuResourceID, index: 1)
        encoder.setArgumentTable(arguments)
        encoder.setComputePipelineState(pipelines.integrate)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: FroxelGrid.width, height: FroxelGrid.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        finishFrame(volume, uniforms: uniforms)
    }

    /// Returns what the frame's surfaces that read the volume bind, or `nil` when the frame has no volume.
    ///
    /// - Parameters:
    ///   - plan: The frame's plan.
    ///   - frame: The slot's buffers, with the uniforms ``encodeFrame(_:frame:shadows:into:)`` wrote.
    /// - Returns: The addresses of the uniforms and the fogs, and the integrated grid and its sampler.
    func binding(for plan: FramePlan, frame: FrameBuffers) -> VolumeBinding? {
        guard plan.volume != nil, let fogs, grid != nil else { return nil }
        return VolumeBinding(
            uniforms: frame.froxelUniforms.gpuAddress, fogs: fogs.gpuAddress, grid: integrated.gpuResourceID,
            sampler: gridSampler.gpuResourceID)
    }

    /// Returns the frame's uniforms.
    ///
    /// - Parameters:
    ///   - volume: The frame's view and lights.
    ///   - plan: The frame's plan, with the sun's map of moving things.
    ///   - shadows: The world's shadow maps, or `nil`.
    /// - Returns: The uniforms.
    private func makeUniforms(_ volume: FroxelFrame, plan: FramePlan, shadows: ShadowMaps?) -> FroxelUniforms {
        var uniforms = FroxelUniforms()
        uniforms.setView(volume.view, previous: lastView.map { ($0, Self.historyWeight) })
        if let sun, shadows?.worldMap != nil {
            uniforms.sunWorld = sun.world.clipFromWorld
            uniforms.sunDirection = SIMD4(sun.world.direction, 1)
            uniforms.shadowBias.x = Self.depthBias(of: sun.world)
            if let moving = plan.sun?.projection, shadows?.movingMap != nil {
                uniforms.sunMoving = moving.clipFromWorld
                uniforms.shadowBias.y = Self.depthBias(of: moving)
                uniforms.sunLight = SIMD4(sun.light / 255, 1)
            } else {
                uniforms.sunLight = SIMD4(sun.light / 255, 0)
            }
        }
        uniforms.gridOrigin = gridPlacing.origin
        uniforms.gridInverseCell = gridPlacing.inverseCell
        uniforms.gridSize = gridPlacing.size
        uniforms.counts = SIMD4(UInt32(fogCount), UInt32(min(volume.lights.count, FroxelLighting.lightCapacity)), 0, 0)
        uniforms.jitter.x = Self.jitter(frame: framesEncoded)
        return uniforms
    }

    /// Returns the sun's bias, ``FroxelLighting/sunBias`` world units, in a sun map's depth units.
    ///
    /// - Parameter projection: The map's projection.
    /// - Returns: The bias; 0 for a map with no depth range.
    static func depthBias(of projection: SunProjection) -> Float {
        let span = projection.heights.upperBound - projection.heights.lowerBound
        return span > 0 ? FroxelLighting.sunBias / span : 0
    }
}
