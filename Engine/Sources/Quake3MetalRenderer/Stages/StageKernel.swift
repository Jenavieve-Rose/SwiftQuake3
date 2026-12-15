// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Metal
import Quake3Foundation

/// The stage maths on the GPU: the `stageVertices` kernel of `Shaders/Stage.metal`, and the wave tables it reads.
///
/// Made once when the renderer starts: the pipeline is compiled and the tables are copied into a buffer that never
/// changes. A pass that draws a stage binds the surface's vertices, the stage's ``StageProgram``, ``tables`` and
/// an output buffer of `MaterialVertex` in its argument table at the ``Binding`` indices, then calls
/// ``dispatch(_:vertexCount:)``; the outputs feed the stage's draw after a barrier. ``StageMaths`` is the Swift
/// reference the kernel is tested against.
///
/// ```swift
/// let kernel = try StageKernel(renderer: renderer)
/// arguments.setAddress(kernel.tables.gpuAddress, index: StageKernel.Binding.tables.rawValue)
/// kernel.dispatch(encoder, vertexCount: vertices.count)
/// ```
public final class StageKernel {
    /// Where the kernel finds its buffers in the argument table.
    public enum Binding: Int, Sendable {
        /// The surface's vertices, `SurfaceVertex` each.
        case vertices = 0

        /// The stage and scene, one ``StageProgram``.
        case program = 1

        /// The wave tables, noise and permutation (``WaveTables/packed``).
        case tables = 2

        /// One `MaterialVertex` for each vertex, written by the kernel.
        case outputs = 3
    }

    /// The compiled kernel.
    let pipeline: any MTLComputePipelineState

    /// The wave tables, noise values and permutation, filled once.
    public let tables: any MTLBuffer

    /// Compiles the kernel and fills the table buffer.
    ///
    /// - Parameter renderer: The renderer whose device, library and compiler are used.
    /// - Throws: `EngineError.fatal` when the pipeline doesn't compile or the buffer can't be made.
    public init(renderer: MetalRenderer) throws(EngineError) {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = "stageVertices"
        function.library = renderer.library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.label = "Stage maths"
        descriptor.computeFunctionDescriptor = function
        do {
            pipeline = try renderer.compiler.makeComputePipelineState(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't compile the stage kernel: \(error)")
        }
        let values = WaveTables.shared.packed
        let made = values.withUnsafeBytes { bytes in
            unsafe bytes.baseAddress.flatMap { base in
                unsafe renderer.device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
            }
        }
        guard let made else { throw EngineError.fatal("Couldn't make the stage tables") }
        made.label = "Stage tables"
        tables = made
    }

    /// Records the kernel over a stage's vertices, one thread each.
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
