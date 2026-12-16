// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
import Quake3Foundation

/// Vertex deforms on the GPU: the `deformVertices` kernel of `Shaders/Deform.metal`.
///
/// Made once when the renderer starts, beside the ``StageKernel`` whose table buffer it reads. For a batch with
/// deforms that move each vertex, the frame binds the batch's vertices, its ``DeformProgram`` and the tables at the
/// ``Binding`` indices and calls ``dispatch(_:vertexCount:)``; the vertices are changed in place, and a barrier
/// follows before the stage kernel reads them. ``DeformMaths`` is the Swift reference the kernel is tested against.
///
/// ```swift
/// let deforms = try DeformKernel(renderer: renderer)
/// arguments.setAddress(stages.tables.gpuAddress, index: DeformKernel.Binding.tables.rawValue)
/// deforms.dispatch(encoder, vertexCount: batch.count)
/// ```
public final class DeformKernel {
    /// Where the kernel finds its buffers in the argument table.
    public enum Binding: Int, Sendable {
        /// The batch's vertices, `SurfaceVertex` each, read and written.
        case vertices = 0

        /// The deforms, one ``DeformProgram``.
        case program = 1

        /// The wave tables, noise and permutation (``WaveTables/packed``), shared with the stage kernel.
        case tables = 2
    }

    /// The compiled kernel.
    let pipeline: any MTLComputePipelineState

    /// Compiles the kernel.
    ///
    /// - Parameter renderer: The renderer whose library and compiler are used.
    /// - Throws: `EngineError.fatal` when the pipeline doesn't compile.
    public init(renderer: MetalRenderer) throws(EngineError) {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = "deformVertices"
        function.library = renderer.library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.label = "Vertex deforms"
        descriptor.computeFunctionDescriptor = function
        do {
            pipeline = try renderer.compiler.makeComputePipelineState(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't compile the deform kernel: \(error)")
        }
    }

    /// Records the kernel over a batch's vertices, one thread each.
    ///
    /// The caller has set the encoder's argument table with every ``Binding``.
    ///
    /// - Parameters:
    ///   - encoder: The compute encoder.
    ///   - vertexCount: The number of vertices, as the program also says.
    public func dispatch(_ encoder: any MTL4ComputeCommandEncoder, vertexCount: Int) {
        guard vertexCount > 0 else { return }
        encoder.setComputePipelineState(pipeline)
        let width = min(pipeline.maxTotalThreadsPerThreadgroup, pipeline.threadExecutionWidth)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: vertexCount, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
    }
}
