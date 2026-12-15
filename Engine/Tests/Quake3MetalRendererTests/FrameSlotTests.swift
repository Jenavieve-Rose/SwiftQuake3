// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// A frame slot's uniform space (chunk 9.1).
@Suite("Frame slots", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct FrameSlotTests {
    @Test("Pushed values are aligned, kept apart and readable at their address")
    func pushesAligned() throws {
        var slot = try FrameSlot(device: try #require(GPUSupport.device), index: 0)
        slot.begin(frame: 1)
        let first = try slot.push(UInt32(0x1234_5678))
        let second = try slot.push(SIMD4<Float>(1, 2, 3, 4))
        let base = slot.uniforms.gpuAddress
        #expect(first == base)
        #expect(second == base + UInt64(FrameSlot.uniformAlignment))
        #expect(slot.uniformsUsed == FrameSlot.uniformAlignment + 16)
        let contents = unsafe slot.uniforms.contents()
        #expect(unsafe contents.load(as: UInt32.self) == 0x1234_5678)
        let vector = unsafe contents.load(fromByteOffset: FrameSlot.uniformAlignment, as: SIMD4<Float>.self)
        #expect(vector == SIMD4(1, 2, 3, 4))
    }

    @Test("A new frame starts the uniforms again and records its number")
    func beginEmpties() throws {
        var slot = try FrameSlot(device: try #require(GPUSupport.device), index: 0)
        slot.begin(frame: 1)
        _ = try slot.push(UInt64(1))
        slot.commandBuffer.endCommandBuffer()
        slot.begin(frame: 4)
        #expect(slot.uniformsUsed == 0)
        #expect(slot.completionValue == 4)
        #expect(try slot.push(UInt64(2)) == slot.uniforms.gpuAddress)
        slot.commandBuffer.endCommandBuffer()
    }

    @Test("A frame that pushes more than the capacity is dropped")
    func overflowDrops() throws {
        var slot = try FrameSlot(device: try #require(GPUSupport.device), index: 0)
        slot.begin(frame: 1)
        for _ in 0..<(FrameSlot.uniformCapacity / FrameSlot.uniformAlignment) {
            _ = try slot.push(UInt8(0))
        }
        #expect(throws: EngineError.drop("A frame's uniforms passed \(FrameSlot.uniformCapacity) bytes")) {
            try slot.push(UInt8(0))
        }
        slot.commandBuffer.endCommandBuffer()
    }
}
