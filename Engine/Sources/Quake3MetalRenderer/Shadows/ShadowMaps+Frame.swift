// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

extension ShadowMaps {
    /// Encodes a frame's shadow maps: the sun's map of moving things, then every shadowed light's six faces.
    ///
    /// Each map is cleared in its own pass, so a map the frame doesn't use keeps nothing from the last. It goes
    /// after the stage maths, because a caster's points may have been moved by a deform; the passes wait for it.
    /// The lights draw the world's casters near each (``LightShadow/worldIndices``), then every moving caster, each
    /// draw instanced once for each of the light's faces.
    ///
    /// ```swift
    /// if plan.fogView != nil { try shadows.encodeFrame(plan, frame: buffers, into: commandBuffer) }
    /// ```
    ///
    /// - Parameters:
    ///   - plan: The frame's plan, with its shadows.
    ///   - frame: The frame slot's buffers, filled with the plan.
    ///   - commandBuffer: The frame's command buffer.
    /// - Throws: `EngineError.fatal` when Metal can't begin a pass.
    func encodeFrame(_ plan: FramePlan, frame: FrameBuffers, into commandBuffer: any MTL4CommandBuffer)
        throws(EngineError)
    {
        arguments.setAddress(frame.shadowViews.gpuAddress, index: 2)
        if let movingMap, plan.sun != nil {
            let encoder = try beginPass(on: movingMap, into: commandBuffer, label: "Sun shadow: moving")
            encoder.barrier(afterQueueStages: .dispatch, beforeStages: .vertex)
            encoder.setRenderPipelineState(pipelines.sunCaster)
            drawCasters(plan, frame: frame, encoder: encoder, light: nil)
            encoder.endEncoding()
        }
        guard let lightMaps, let worldPoints, !plan.lightShadows.isEmpty else { return }
        let encoder = try beginPass(on: lightMaps, into: commandBuffer, label: "Light shadows")
        encoder.barrier(afterQueueStages: .dispatch, beforeStages: .vertex)
        encoder.setRenderPipelineState(pipelines.lightWorld)
        arguments.setAddress(worldPoints.gpuAddress, index: 0)
        encoder.setArgumentTable(arguments, stages: .vertex)
        for light in plan.lightShadows where !light.worldIndices.isEmpty {
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: light.worldIndices.count, indexType: .uint32,
                indexBuffer: frame.indexAddress(light.worldIndices.lowerBound),
                indexBufferLength: light.worldIndices.count * MemoryLayout<UInt32>.stride, instanceCount: 6,
                baseVertex: 0, baseInstance: 6 * light.slot)
        }
        encoder.setRenderPipelineState(pipelines.lightCaster)
        for light in plan.lightShadows { drawCasters(plan, frame: frame, encoder: encoder, light: light.slot) }
        encoder.endEncoding()
    }

    /// Draws every moving caster of a frame, into the sun's map or a light's six faces.
    ///
    /// - Parameters:
    ///   - plan: The frame's plan.
    ///   - frame: The frame slot's buffers.
    ///   - encoder: The pass's encoder, with the caster pipeline set.
    ///   - light: The light's slot, whose faces are drawn with six instances; `nil` for the sun's map.
    private func drawCasters(
        _ plan: FramePlan, frame: FrameBuffers, encoder: any MTL4RenderCommandEncoder, light: Int?
    ) {
        let stride = UInt64(MemoryLayout<SurfaceVertex>.stride)
        for caster in plan.shadowCasters {
            arguments.setAddress(frame.vertices.gpuAddress + UInt64(caster.vertices.lowerBound) * stride, index: 0)
            arguments.setAddress(frame.transformAddress(caster.transform), index: 1)
            encoder.setArgumentTable(arguments, stages: .vertex)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: caster.indices.count, indexType: .uint32,
                indexBuffer: frame.indexAddress(caster.indices.lowerBound),
                indexBufferLength: caster.indices.count * MemoryLayout<UInt32>.stride,
                instanceCount: light == nil ? 1 : 6,
                baseVertex: 0, baseInstance: 6 * (light ?? 0))
        }
    }
}
