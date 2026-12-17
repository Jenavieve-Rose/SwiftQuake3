// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

@testable import Quake3MetalRenderer

/// Runs the stage kernel or the deform kernel over a few vertices and reads its outputs back, and runs the layout
/// report.
///
/// Everything is made once: the kernels, shared buffers for the vertices, the programs, the outputs and the layout
/// report, an argument table, a residency set and one command buffer. Each run records one compute pass, commits
/// it and waits.
///
/// ```swift
/// let harness = try StageKernelHarness(renderer: renderer)
/// let outputs = try harness.run(program, vertices: vertices)
/// ```
final class StageKernelHarness {
    /// The most vertices one run works on.
    static let vertexCapacity = 64

    /// The number of values `shaderLayouts` writes.
    static let layoutCount = 109

    /// The renderer whose queue runs the kernel.
    let renderer: MetalRenderer

    /// The kernel under test.
    let kernel: StageKernel

    /// The deform kernel under test, which reads the stage kernel's tables.
    let deforms: DeformKernel

    /// The pipeline of `shaderLayouts`.
    private let layoutPipeline: any MTLComputePipelineState

    /// The surface's vertices.
    private let vertices: any MTLBuffer

    /// The stage's program.
    private let program: any MTLBuffer

    /// The deforms' program.
    private let deformProgram: any MTLBuffer

    /// The kernel's outputs.
    private let outputs: any MTLBuffer

    /// The layout report's values.
    private let layout: any MTLBuffer

    /// The kernel's bindings.
    private let arguments: any MTL4ArgumentTable

    /// The residency set of the buffers.
    private let residency: any MTLResidencySet

    /// The allocator the command buffer records into.
    private let allocator: any MTL4CommandAllocator

    /// The command buffer each run records.
    private let commandBuffer: any MTL4CommandBuffer

    /// The event the queue signals after each run.
    private let finished: any MTLSharedEvent

    /// The number of runs committed.
    private var submissions: UInt64 = 0

    /// Makes the kernel, the buffers and the bindings.
    ///
    /// - Parameter renderer: The renderer to run on.
    /// - Throws: `EngineError` or Metal's error when something can't be made.
    init(renderer: MetalRenderer) throws {
        self.renderer = renderer
        let device = renderer.device
        kernel = try StageKernel(renderer: renderer)
        deforms = try DeformKernel(renderer: renderer)
        let function = MTL4LibraryFunctionDescriptor()
        function.name = "shaderLayouts"
        function.library = renderer.library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.computeFunctionDescriptor = function
        layoutPipeline = try renderer.compiler.makeComputePipelineState(descriptor: descriptor)
        func buffer(_ length: Int) throws -> any MTLBuffer {
            guard let made = device.makeBuffer(length: length, options: .storageModeShared) else {
                throw EngineError.fatal("Couldn't make a stage harness buffer")
            }
            return made
        }
        vertices = try buffer(Self.vertexCapacity * MemoryLayout<SurfaceVertex>.stride)
        program = try buffer(MemoryLayout<StageProgram>.stride)
        deformProgram = try buffer(MemoryLayout<DeformProgram>.stride)
        outputs = try buffer(Self.vertexCapacity * MemoryLayout<MaterialVertex>.stride)
        layout = try buffer(Self.layoutCount * MemoryLayout<UInt32>.stride)
        guard let finished = device.makeSharedEvent(), let commandBuffer = device.makeCommandBuffer() else {
            throw EngineError.fatal("Couldn't make the stage harness's command buffer")
        }
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = 4
        arguments = try device.makeArgumentTable(descriptor: table)
        arguments.setAddress(vertices.gpuAddress, index: StageKernel.Binding.vertices.rawValue)
        arguments.setAddress(program.gpuAddress, index: StageKernel.Binding.program.rawValue)
        arguments.setAddress(kernel.tables.gpuAddress, index: StageKernel.Binding.tables.rawValue)
        arguments.setAddress(outputs.gpuAddress, index: StageKernel.Binding.outputs.rawValue)
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations([vertices, program, deformProgram, outputs, layout, kernel.tables])
        residency.commit()
        renderer.queue.addResidencySet(residency)
        allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        self.finished = finished
        self.commandBuffer = commandBuffer
    }

    deinit {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        renderer.queue.removeResidencySet(residency)
    }

    /// Runs the kernel over vertices and returns its outputs.
    ///
    /// - Parameters:
    ///   - stage: The stage's program, whose vertex count is `surface`'s.
    ///   - surface: The vertices, at most ``vertexCapacity``.
    /// - Returns: One output for each vertex.
    /// - Throws: `EngineError.fatal` when the encoder can't be made or the GPU doesn't finish.
    func run(_ stage: StageProgram, vertices surface: [SurfaceVertex]) throws -> [MaterialVertex] {
        precondition(surface.count <= Self.vertexCapacity)
        surface.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe vertices.contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
        unsafe program.contents().storeBytes(of: stage, as: StageProgram.self)
        try record { encoder in
            encoder.setArgumentTable(arguments)
            kernel.dispatch(encoder, vertexCount: surface.count)
        }
        let results = unsafe UnsafeBufferPointer(
            start: outputs.contents().assumingMemoryBound(to: MaterialVertex.self), count: surface.count)
        return unsafe Array(results)
    }

    /// Runs the deform kernel over vertices and returns them as it left them.
    ///
    /// - Parameters:
    ///   - deform: The deforms' program, whose vertex count is `surface`'s.
    ///   - surface: The vertices, at most ``vertexCapacity``.
    /// - Returns: The deformed vertices.
    /// - Throws: `EngineError.fatal` when the encoder can't be made or the GPU doesn't finish.
    func run(_ deform: DeformProgram, vertices surface: [SurfaceVertex]) throws -> [SurfaceVertex] {
        precondition(surface.count <= Self.vertexCapacity)
        surface.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe vertices.contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
        unsafe deformProgram.contents().storeBytes(of: deform, as: DeformProgram.self)
        arguments.setAddress(deformProgram.gpuAddress, index: DeformKernel.Binding.program.rawValue)
        defer { arguments.setAddress(program.gpuAddress, index: StageKernel.Binding.program.rawValue) }
        try record { encoder in
            encoder.setArgumentTable(arguments)
            deforms.dispatch(encoder, vertexCount: surface.count)
        }
        let results = unsafe UnsafeBufferPointer(
            start: vertices.contents().assumingMemoryBound(to: SurfaceVertex.self), count: surface.count)
        return unsafe Array(results)
    }

    /// Returns the layout of the shared structures, as `shaderLayouts` reports it.
    ///
    /// - Returns: The ``layoutCount`` values: for each structure its size, alignment and field offsets.
    /// - Throws: `EngineError.fatal` when the encoder can't be made or the GPU doesn't finish.
    func shaderLayout() throws -> [Int] {
        arguments.setAddress(layout.gpuAddress, index: 0)
        defer { arguments.setAddress(vertices.gpuAddress, index: StageKernel.Binding.vertices.rawValue) }
        try record { encoder in
            encoder.setComputePipelineState(layoutPipeline)
            encoder.setArgumentTable(arguments)
            let one = MTLSize(width: 1, height: 1, depth: 1)
            encoder.dispatchThreads(threadsPerGrid: one, threadsPerThreadgroup: one)
        }
        let values = unsafe UnsafeBufferPointer(
            start: layout.contents().assumingMemoryBound(to: UInt32.self), count: Self.layoutCount)
        return unsafe values.map { Int($0) }
    }

    /// Records one compute pass, commits it and waits for the GPU to finish.
    ///
    /// - Parameter encode: Called once with the pass's encoder, to record the work.
    /// - Throws: `EngineError.fatal` when the encoder can't be made or the GPU doesn't finish in time.
    private func record(_ encode: (any MTL4ComputeCommandEncoder) -> Void) throws {
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        submissions += 1
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            commandBuffer.endCommandBuffer()
            renderer.queue.signalEvent(finished, value: submissions)
            throw EngineError.fatal("Couldn't begin the stage harness's pass")
        }
        encode(encoder)
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: submissions)
        guard finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the stage harness's pass")
        }
    }
}
