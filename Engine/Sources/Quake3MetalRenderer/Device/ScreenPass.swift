// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The last pass of every frame: copies the finished frame into the surface's target.
///
/// ``MetalRenderer`` makes one at setup. Its pipeline (`screenVertex` and `screenFragment`, in
/// `Shaders/Screen.metal`) is compiled then, for the surface's pixel format, and never again. Its argument
/// table binds the frame texture; ``bind(frame:)`` sets it at setup and after a resize. Each frame,
/// ``encode(into:target:)`` draws one triangle over the target. Overbright and gamma belong in this pass
/// (design doc 6.4) and replace 1.32b's hardware gamma ramp (`GLimp_SetGamma`).
///
/// ```swift
/// let pass = try ScreenPass(device: device, library: library, compiler: compiler, pixelFormat: .bgra8Unorm)
/// pass.bind(frame: targets.frame)
/// pass.encode(into: slot.commandBuffer, target: target.texture)
/// ```
struct ScreenPass {
    /// The frame texture's index in the argument table and in the fragment function's parameters.
    static let frameTextureIndex = 0

    /// The pipeline that draws the full-screen triangle.
    let pipeline: any MTLRenderPipelineState

    /// The argument table the fragment stage reads the frame texture from.
    let arguments: any MTL4ArgumentTable

    /// Compiles the pass's pipeline and makes its argument table.
    ///
    /// - Parameters:
    ///   - device: The renderer's device.
    ///   - library: The module's default library, which holds `screenVertex` and `screenFragment`.
    ///   - compiler: The renderer's pipeline compiler.
    ///   - pixelFormat: The surface's pixel format, which the pipeline writes.
    /// - Throws: `EngineError.fatal` when the pipeline or the table can't be made.
    init(
        device: any MTLDevice, library: any MTLLibrary, compiler: any MTL4Compiler, pixelFormat: MTLPixelFormat
    ) throws(EngineError) {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.name = "screenVertex"
        vertexFunction.library = library
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.name = "screenFragment"
        fragmentFunction.library = library
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "Screen pass"
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = pixelFormat
        let tableDescriptor = MTL4ArgumentTableDescriptor()
        tableDescriptor.label = "Screen pass"
        tableDescriptor.maxTextureBindCount = Self.frameTextureIndex + 1
        do {
            pipeline = try compiler.makeRenderPipelineState(descriptor: descriptor)
            arguments = try device.makeArgumentTable(descriptor: tableDescriptor)
        } catch {
            throw EngineError.fatal("Couldn't set up the screen pass: \(error)")
        }
    }

    /// Binds the texture the pass copies from.
    ///
    /// Call it only when no frame the GPU has not finished uses the table.
    ///
    /// - Parameter frame: The texture the scene and 2D passes draw into, the size of the surface.
    func bind(frame: any MTLTexture) {
        arguments.setTexture(frame.gpuResourceID, index: Self.frameTextureIndex)
    }

    /// Records the pass: waits for the earlier passes' writes, then draws the frame over `target`.
    ///
    /// Metal 4 tracks no resources, so the encoder starts with a barrier: its fragment stage waits for
    /// every earlier fragment stage on the queue, which wrote the frame texture.
    ///
    /// - Parameters:
    ///   - commandBuffer: The frame's command buffer, begun.
    ///   - target: The texture to draw into, the size of the frame texture.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    func encode(into commandBuffer: any MTL4CommandBuffer, target: any MTLTexture) throws(EngineError) {
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the screen pass")
        }
        encoder.label = "Screen pass"
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .fragment)
        encoder.setRenderPipelineState(pipeline)
        encoder.setArgumentTable(arguments, stages: .fragment)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
