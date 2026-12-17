// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// A command buffer for each frame slot in which one piece of a frame's last render pass is recorded, at the same
/// time as the other lanes' pieces (chunk 10.8, D-11).
///
/// Metal 4 lets one render pass be recorded in pieces: the first piece's encoder is *suspending*, the middle ones
/// both *resuming* and *suspending*, the last *resuming*, and their command buffers are committed together in
/// that order, so the GPU runs one pass. ``FrameEncoder`` splits a long run of draws into consecutive pieces,
/// records the first in the frame's own command buffer and each other in a lane, makes every encoder, records the
/// pieces on several threads from values resolved beforehand, ends the encoders, and commits the lanes after the
/// frame's own command buffer, in lane order. Each lane has its own
/// argument table, because two pieces bind at the same time.
///
/// ```swift
/// let lanes = try (0..<FrameEncoder.laneCount).map { try EncodingLane(device: device, index: $0) }
/// lanes[0].begin(slot: 1)
/// ```
final class EncodingLane {
    /// Each frame slot's allocator, reset when the lane starts that slot's frame.
    let allocators: [any MTL4CommandAllocator]

    /// Each frame slot's command buffer, begun again for each frame the lane records in.
    let buffers: [any MTL4CommandBuffer]

    /// The lane's bindings.
    let arguments: any MTL4ArgumentTable

    /// Makes a lane's allocators, command buffers and argument table.
    ///
    /// - Parameters:
    ///   - device: The device.
    ///   - index: The lane's number, used in labels.
    /// - Throws: `EngineError.fatal` when the device can't make one of them.
    init(device: any MTLDevice, index: Int) throws(EngineError) {
        var allocators: [any MTL4CommandAllocator] = []
        var buffers: [any MTL4CommandBuffer] = []
        for slot in 0..<MetalRenderer.framesInFlight {
            let descriptor = MTL4CommandAllocatorDescriptor()
            descriptor.label = "Lane \(index), slot \(slot)"
            do {
                allocators.append(try device.makeCommandAllocator(descriptor: descriptor))
            } catch {
                throw EngineError.fatal("Couldn't make encoding lane \(index)'s allocator: \(error)")
            }
            guard let buffer = device.makeCommandBuffer() else {
                throw EngineError.fatal("Couldn't make encoding lane \(index)'s command buffer")
            }
            buffer.label = "Lane \(index), slot \(slot)"
            buffers.append(buffer)
        }
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = 6
        // The third texture and sampler are volumetric fog's grid.
        table.maxTextureBindCount = 3
        table.maxSamplerStateBindCount = 3
        do {
            arguments = try device.makeArgumentTable(descriptor: table)
        } catch {
            throw EngineError.fatal("Couldn't make encoding lane \(index)'s argument table: \(error)")
        }
        self.allocators = allocators
        self.buffers = buffers
    }

    /// Starts a frame in a slot: resets its allocator and begins its command buffer.
    ///
    /// - Precondition: The GPU has finished the slot's previous frame.
    /// - Parameter slot: The frame slot.
    func begin(slot: Int) {
        allocators[slot].reset()
        buffers[slot].beginCommandBuffer(allocator: allocators[slot])
    }
}

/// The encoders and tables of a frame's lanes, handed to the threads that record the pieces.
///
/// Metal's encoders and tables aren't `Sendable`, because one may not be used from two threads at once. Here
/// each recording thread takes only its own index's pair, the calling thread waits until all have finished,
/// and it alone makes and ends the encoders, so no pair is ever used by two threads at once; the compiler can't
/// see that, hence the unchecked conformance.
@unsafe struct LanePieces: @unchecked Sendable {
    /// Each piece's encoder, begun, in lane order.
    let encoders: [any MTL4RenderCommandEncoder]

    /// Each piece's argument table, in lane order.
    let tables: [any MTL4ArgumentTable]
}
