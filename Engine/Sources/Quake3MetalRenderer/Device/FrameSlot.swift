// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// What one frame in flight owns: its command allocator, its command buffer and its uniform space.
///
/// ``MetalRenderer`` keeps ``MetalRenderer/framesInFlight`` slots and uses them in turn. A slot is reused only
/// when the GPU has finished the frame it last held (``completionValue``); its allocator is then reset and its
/// uniform space emptied, so no memory the GPU may still read is ever written (design doc 6.4).
///
/// ```swift
/// var slot = try FrameSlot(device: device, index: 0)
/// slot.begin(frame: 1)
/// let address = try slot.push(SIMD4<Float>(1, 1, 1, 1))
/// ```
struct FrameSlot {
    /// The size of each slot's uniform buffer in bytes: 256 KiB.
    static let uniformCapacity = 256 * 1024

    /// The alignment of every value pushed into the uniform buffer, in bytes.
    ///
    /// 256 bytes satisfies the constant-buffer offset rules of every Metal GPU family.
    static let uniformAlignment = 256

    /// The allocator the slot's command buffer records into, reset each time the slot starts a frame.
    let allocator: any MTL4CommandAllocator

    /// The command buffer the slot's frame is recorded into, begun again for each frame.
    let commandBuffer: any MTL4CommandBuffer

    /// The shared buffer that holds the slot's per-frame uniforms.
    let uniforms: any MTLBuffer

    /// The number of the frame the slot last started, which the frame's completion event reaches when
    /// the GPU has finished it; 0 before its first frame.
    private(set) var completionValue: UInt64 = 0

    /// The number of bytes of ``uniforms`` used by the slot's current frame.
    private(set) var uniformsUsed = 0

    /// Makes the slot's allocator, command buffer and uniform buffer.
    ///
    /// - Parameters:
    ///   - device: The device to make them on.
    ///   - index: The slot's position among the frames in flight, used in labels.
    /// - Throws: `EngineError.fatal` when the device can't make one of them.
    init(device: any MTLDevice, index: Int) throws(EngineError) {
        let allocatorDescriptor = MTL4CommandAllocatorDescriptor()
        allocatorDescriptor.label = "Frame slot \(index)"
        do {
            allocator = try device.makeCommandAllocator(descriptor: allocatorDescriptor)
        } catch {
            throw EngineError.fatal("Couldn't make frame slot \(index)'s command allocator: \(error)")
        }
        guard let commandBuffer = device.makeCommandBuffer() else {
            throw EngineError.fatal("Couldn't make frame slot \(index)'s command buffer")
        }
        guard let uniforms = device.makeBuffer(length: Self.uniformCapacity, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make frame slot \(index)'s uniform buffer")
        }
        commandBuffer.label = "Frame slot \(index)"
        uniforms.label = "Frame slot \(index) uniforms"
        self.commandBuffer = commandBuffer
        self.uniforms = uniforms
    }

    /// Starts `frame` in this slot: resets the allocator, begins the command buffer and empties the uniforms.
    ///
    /// - Precondition: The GPU has finished the slot's previous frame.
    /// - Parameter frame: The new frame's number, which its completion event will reach.
    mutating func begin(frame: UInt64) {
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        completionValue = frame
        uniformsUsed = 0
    }

    /// Copies `value` into the slot's uniform buffer and returns its GPU address.
    ///
    /// The address stays valid until the slot starts its next frame. Bind it in an argument table with
    /// `setAddress(_:index:)`.
    ///
    /// - Parameter value: The value, laid out as the shader that reads it expects.
    /// - Returns: The GPU address of the copy, a multiple of ``uniformAlignment`` past the buffer's start.
    /// - Throws: `EngineError.drop` when the frame has used up the slot's ``uniformCapacity``.
    mutating func push<Value: BitwiseCopyable>(_ value: Value) throws(EngineError) -> MTLGPUAddress {
        let offset = (uniformsUsed + Self.uniformAlignment - 1) / Self.uniformAlignment * Self.uniformAlignment
        let size = MemoryLayout<Value>.size
        guard offset + size <= Self.uniformCapacity else {
            throw EngineError.drop("A frame's uniforms passed \(Self.uniformCapacity) bytes")
        }
        unsafe uniforms.contents().storeBytes(of: value, toByteOffset: offset, as: Value.self)
        uniformsUsed = offset + size
        return uniforms.gpuAddress + UInt64(offset)
    }
}
