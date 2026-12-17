// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The pipelines that clear a 3D view's rectangle before it is drawn (`RB_BeginDrawingView`, `tr_backend.c`).
///
/// id cleared the depth buffer, and with `r_fastsky` the colour buffer too, inside the view's scissor. A Metal
/// pass can only clear its whole target as it starts, so ``FrameEncoder`` draws one triangle over the viewport
/// (`Shaders/ViewClear.metal`) at depth 1 instead, with the depth test off and depth written, and the stencil set
/// to 0. Both pipelines and the depth state are made when the encoder is, and again when the frame's number of
/// samples changes (``FrameEncoder/matchSampleCount()``).
///
/// ```swift
/// clear.encode(into: encoder, clearsColour: view.clearsColour)
/// ```
struct ViewClear: Sendable {
    /// The pipeline that clears colour to black and depth.
    let colourAndDepth: any MTLRenderPipelineState

    /// The pipeline that clears depth alone.
    let depthOnly: any MTLRenderPipelineState

    /// Writes depth everywhere the triangle covers.
    let depthState: any MTLDepthStencilState

    /// The samples a pixel has in the targets the pipelines draw into.
    let sampleCount: Int

    /// Creates the pipelines and the depth state, for the renderer's current number of samples.
    ///
    /// - Parameter renderer: The renderer, whose compiler, library, device and targets are used.
    /// - Throws: `EngineError.fatal` when Metal can't make one of them.
    init(renderer: MetalRenderer) throws(EngineError) {
        func pipeline(writesColour: Bool) throws(EngineError) -> any MTLRenderPipelineState {
            let vertexFunction = MTL4LibraryFunctionDescriptor()
            vertexFunction.name = "viewClearVertex"
            vertexFunction.library = renderer.library
            let fragmentFunction = MTL4LibraryFunctionDescriptor()
            fragmentFunction.name = "viewClearFragment"
            fragmentFunction.library = renderer.library
            let descriptor = MTL4RenderPipelineDescriptor()
            descriptor.label = writesColour ? "View clear" : "View depth clear"
            descriptor.vertexFunctionDescriptor = vertexFunction
            descriptor.fragmentFunctionDescriptor = fragmentFunction
            descriptor.colorAttachments[0].pixelFormat = MaterialPipelines.colourFormat
            descriptor.colorAttachments[0].writeMask = writesColour ? .all : []
            descriptor.rasterSampleCount = renderer.sampleCount
            do {
                return try renderer.compiler.makeRenderPipelineState(descriptor: descriptor)
            } catch {
                throw EngineError.fatal("Couldn't make the view clear's pipeline: \(error)")
            }
        }
        sampleCount = renderer.sampleCount
        colourAndDepth = try pipeline(writesColour: true)
        depthOnly = try pipeline(writesColour: false)
        let depth = MTLDepthStencilDescriptor()
        depth.label = "View clear"
        depth.depthCompareFunction = .always
        depth.isDepthWriteEnabled = true
        // The stencil goes back to 0 too, the reference every pass keeps, as `r_shadows 2` cleared it.
        let stencil = MTLStencilDescriptor()
        stencil.stencilCompareFunction = .always
        stencil.depthStencilPassOperation = .replace
        depth.frontFaceStencil = stencil
        depth.backFaceStencil = stencil
        guard let state = renderer.device.makeDepthStencilState(descriptor: depth) else {
            throw EngineError.fatal("Couldn't make the view clear's depth state")
        }
        depthState = state
    }

    /// Encodes the clear of the viewport and scissor already set on `encoder`.
    ///
    /// - Parameters:
    ///   - encoder: The pass's encoder; its pipeline, depth state and cull mode are changed.
    ///   - clearsColour: Whether the colour is cleared to black as well as the depth.
    func encode(into encoder: any MTL4RenderCommandEncoder, clearsColour: Bool) {
        encoder.setRenderPipelineState(clearsColour ? colourAndDepth : depthOnly)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
