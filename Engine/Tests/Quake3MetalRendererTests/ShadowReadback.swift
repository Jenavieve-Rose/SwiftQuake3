// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import Testing

@testable import Quake3MetalRenderer

/// Reads volumetric fog's shadow maps back from the GPU, for the shadow tests (doc D-21).
///
/// The maps are private, so their texels are copied into a shared buffer on the renderer's queue and read when the
/// GPU has finished. Each call makes its own buffer and command buffer: it is for tests, never for frames.
///
/// ```swift
/// let depths = try ShadowReadback.depths(of: try #require(shadows.worldMap), renderer: probe.scene.renderer)
/// ```
enum ShadowReadback {
    /// Returns a depth map's texels, layer after layer for an array, each layer's top row first.
    ///
    /// - Parameters:
    ///   - texture: A square `depth32Float` map, or an array of them.
    ///   - renderer: The renderer whose queue draws it.
    /// - Returns: The depths: layer `n`'s texel at (x, y) is at `(n * height + y) * width + x`.
    /// - Throws: `EngineError.fatal` when Metal can't make what the copy needs or the GPU doesn't finish.
    static func depths(of texture: any MTLTexture, renderer: MetalRenderer) throws -> [Float] {
        let device = renderer.device
        let layerCount = texture.width * texture.height
        let layers = texture.textureType == .type2DArray ? texture.arrayLength : 1
        let layerLength = layerCount * MemoryLayout<Float>.stride
        guard let buffer = device.makeBuffer(length: layerLength * layers, options: .storageModeShared),
            let commandBuffer = device.makeCommandBuffer(), let finished = device.makeSharedEvent()
        else { throw EngineError.fatal("Couldn't make the read-back") }
        let allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        let residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocation(buffer)
        residency.commit()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        commandBuffer.useResidencySet(residency)
        let encoder = try #require(commandBuffer.makeComputeCommandEncoder())
        for layer in 0..<layers {
            encoder.copy(
                sourceTexture: texture, sourceSlice: layer, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), destinationBuffer: buffer,
                destinationOffset: layer * layerLength,
                destinationBytesPerRow: texture.width * MemoryLayout<Float>.stride,
                destinationBytesPerImage: 0)
        }
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: 1)
        guard finished.wait(untilSignaledValue: 1, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The read-back didn't finish")
        }
        return unsafe [Float](
            UnsafeBufferPointer(
                start: buffer.contents().assumingMemoryBound(to: Float.self), count: layerCount * layers))
    }
}
