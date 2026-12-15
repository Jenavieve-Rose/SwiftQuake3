// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// One frame slot's buffers for its plan: surface vertices, indices, stage programs and the kernel's outputs.
///
/// Shared storage, because the CPU fills the first three each frame; the outputs are only the GPU's, so they are
/// private. ``FrameEncoder`` makes one for each frame in flight at setup.
///
/// ```swift
/// let buffers = try FrameBuffers(device: device, slot: 0)
/// buffers.fill(plan)
/// ```
struct FrameBuffers {
    /// The plan's surface vertices.
    let vertices: any MTLBuffer

    /// The plan's indices.
    let indices: any MTLBuffer

    /// One ``StageProgram`` for each pass.
    let programs: any MTLBuffer

    /// The kernel's outputs, one `MaterialVertex` for each vertex of each pass.
    let outputs: any MTLBuffer

    /// The films' frames on their way to their textures.
    let cinematics: any MTLBuffer

    /// The matrices from each batch's space to clip space, in the plan's order.
    let transforms: any MTLBuffer

    /// Makes the buffers.
    ///
    /// - Parameters:
    ///   - device: The device.
    ///   - slot: The slot's number, for labels.
    /// - Throws: `EngineError.fatal` when a buffer can't be made.
    init(device: any MTLDevice, slot: Int) throws(EngineError) {
        func make(_ length: Int, _ options: MTLResourceOptions, _ name: String) throws(EngineError) -> any MTLBuffer {
            guard let buffer = device.makeBuffer(length: length, options: options) else {
                throw EngineError.fatal("Couldn't make the frame's \(name) buffer")
            }
            buffer.label = "Frame \(slot) \(name)"
            return buffer
        }
        vertices = try make(
            FrameEncoder.vertexCapacity * MemoryLayout<SurfaceVertex>.stride, .storageModeShared, "vertices")
        indices = try make(FrameEncoder.indexCapacity * MemoryLayout<UInt32>.stride, .storageModeShared, "indices")
        programs = try make(
            FrameEncoder.drawCapacity * MemoryLayout<StageProgram>.stride, .storageModeShared, "programs")
        outputs = try make(
            FrameEncoder.outputCapacity * MemoryLayout<MaterialVertex>.stride, .storageModePrivate, "outputs")
        cinematics = try make(FrameEncoder.cinematicCapacity, .storageModeShared, "cinematics")
        transforms = try make(
            FrameEncoder.transformCapacity * MemoryLayout<MaterialUniforms>.stride, .storageModeShared, "transforms")
    }

    /// Every buffer, for the renderer's residency set.
    var allocations: [any MTLAllocation] { [vertices, indices, programs, outputs, cinematics, transforms] }

    /// Copies a plan's vertices, indices and programs into the buffers, which must be large enough.
    ///
    /// - Parameter plan: The plan.
    func fill(_ plan: FramePlan) {
        Self.copy(plan.vertices, into: vertices)
        Self.copy(plan.indices, into: indices)
        Self.copy(plan.draws.map(\.program), into: programs)
        Self.copy(plan.transforms.map { MaterialUniforms(clipFromWorld: $0) }, into: transforms)
    }

    /// Returns the address of a pass's program.
    ///
    /// - Parameter number: The pass's number in the plan.
    /// - Returns: The address.
    func programAddress(_ number: Int) -> MTLGPUAddress {
        programs.gpuAddress + UInt64(number * MemoryLayout<StageProgram>.stride)
    }

    /// Returns the address of an output vertex.
    ///
    /// - Parameter index: The output's number, counted over every pass.
    /// - Returns: The address.
    func outputAddress(_ index: Int) -> MTLGPUAddress {
        outputs.gpuAddress + UInt64(index * MemoryLayout<MaterialVertex>.stride)
    }

    /// Returns the address of a batch's matrix.
    ///
    /// - Parameter index: The matrix's number in the plan's ``FramePlan/transforms``.
    /// - Returns: The address.
    func transformAddress(_ index: Int) -> MTLGPUAddress {
        transforms.gpuAddress + UInt64(index * MemoryLayout<MaterialUniforms>.stride)
    }

    /// Returns the address of an index.
    ///
    /// - Parameter index: The index's number in the plan.
    /// - Returns: The address.
    func indexAddress(_ index: Int) -> MTLGPUAddress {
        indices.gpuAddress + UInt64(index * MemoryLayout<UInt32>.stride)
    }

    /// Copies the films' frames into ``cinematics``, one after another, and returns where each starts.
    ///
    /// - Parameter uploads: The frames, whose bytes together fit ``FrameEncoder/cinematicCapacity``.
    /// - Returns: Each frame's first byte in the buffer, in order.
    func fillCinematics(_ uploads: [CinematicUpload]) -> [Int] {
        var offset = 0
        var offsets: [Int] = []
        for upload in uploads {
            offsets.append(offset)
            upload.frame.pixels.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress {
                    unsafe (cinematics.contents() + offset).copyMemory(from: base, byteCount: bytes.count)
                }
            }
            offset += upload.frame.pixels.count
        }
        return offsets
    }

    /// Copies values to the start of a shared buffer.
    ///
    /// - Parameters:
    ///   - values: The values.
    ///   - buffer: The buffer, large enough.
    private static func copy<Value: BitwiseCopyable>(_ values: [Value], into buffer: any MTLBuffer) {
        values.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe buffer.contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
    }
}
