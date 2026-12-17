// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import Testing

@testable import Quake3MetalRenderer

/// Reads volumetric fog's froxel grids back from the GPU, for the volume tests (doc D-21).
///
/// The grids are private `rgba16Float` 3D textures, so their texels are copied into a shared buffer on the
/// renderer's queue and widened to single precision when the GPU has finished. Each call makes its own buffer and
/// command buffer: it is for tests, never for frames.
///
/// ```swift
/// let integrated = try VolumeReadback.values(of: volume.integrated, renderer: probe.scene.renderer)
/// ```
enum VolumeReadback {
    /// Returns a 3D grid's texels, slice after slice, each slice's top row first.
    ///
    /// - Parameters:
    ///   - texture: An `rgba16Float` texture, 3D or 2D.
    ///   - renderer: The renderer whose queue wrote it.
    /// - Returns: The values: the texel at (x, y, z) is at `(z * height + y) * width + x`.
    /// - Throws: `EngineError.fatal` when Metal can't make what the copy needs or the GPU doesn't finish.
    static func values(of texture: any MTLTexture, renderer: MetalRenderer) throws -> [SIMD4<Float>] {
        let device = renderer.device
        let count = texture.width * texture.height * texture.depth
        let stride = MemoryLayout<SIMD4<Float16>>.stride
        guard let buffer = device.makeBuffer(length: count * stride, options: .storageModeShared),
            let commandBuffer = device.makeCommandBuffer(), let finished = device.makeSharedEvent()
        else { throw EngineError.fatal("Couldn't make the read-back") }
        let allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        let residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocation(buffer)
        residency.commit()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        commandBuffer.useResidencySet(residency)
        let encoder = try #require(commandBuffer.makeComputeCommandEncoder())
        encoder.copy(
            sourceTexture: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: texture.width, height: texture.height, depth: texture.depth),
            destinationBuffer: buffer, destinationOffset: 0, destinationBytesPerRow: texture.width * stride,
            destinationBytesPerImage: texture.width * texture.height * stride)
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: 1)
        guard finished.wait(untilSignaledValue: 1, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The read-back didn't finish")
        }
        let halves = unsafe [SIMD4<Float16>](
            UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: SIMD4<Float16>.self), count: count))
        return halves.map { SIMD4<Float>($0) }
    }
}
