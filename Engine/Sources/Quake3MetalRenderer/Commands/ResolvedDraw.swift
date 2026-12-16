// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// One pass of a plan with every binding looked up, ready to be recorded on any thread.
///
/// ``FrameEncoder`` makes these on the calling thread, where the texture cache and the pipelines are, so that
/// recording needs only values: pipeline and depth states, resource IDs and GPU addresses.
///
/// ```swift
/// ResolvedDraw.record(draws[piece], views: views, layout: layout, encoder: encoder, arguments: table)
/// ```
struct ResolvedDraw: Sendable {
    /// The material pass's pipeline.
    let pipeline: any MTLRenderPipelineState

    /// The depth test and write.
    let depthState: any MTLDepthStencilState

    /// The first and second textures' resource IDs.
    let textures: (MTLResourceID, MTLResourceID)

    /// The first and second textures' samplers' resource IDs.
    let samplers: (MTLResourceID, MTLResourceID)

    /// The addresses of the first and second textures' ``TextureWindow``s.
    let windows: (MTLGPUAddress, MTLGPUAddress)

    /// The address of the stage kernel's first output vertex for the pass.
    let outputs: MTLGPUAddress

    /// The address of the pass's ``MaterialUniforms``: its entity's matrix, or 2D's projection.
    let uniforms: MTLGPUAddress

    /// The address of the pass's first index.
    let indices: MTLGPUAddress

    /// The number of indices.
    let indexCount: Int

    /// Which faces are culled.
    let cullMode: MTLCullMode

    /// A Boolean value that indicates whether the pass takes decals' depth bias.
    let hasPolygonOffset: Bool

    /// The 3D view the pass belongs to, as an index of ``FramePlan/views``, or `nil` for 2D's whole screen.
    let view: Int?

    /// The part of the depth range the draw uses (``StageDraw/depthRange``).
    let depthRange: Calibration.DepthRange

    /// The byte offset in the pass's visibility results where the draw records whether any pixel passed, or
    /// `nil` for a draw that records nothing.
    var visibilityOffset: Int?

    /// What the draw's indices make (``StageDraw/primitive``).
    var primitive = DrawPrimitive.triangles
}

/// What every piece of a render pass shares: the frame's views, the view clear, the target's size and the
/// depth bias.
struct PassLayout: Sendable {
    /// The plan's 3D views.
    let views: [PlannedView]

    /// The pipelines that clear a view's rectangle.
    let viewClear: ViewClear

    /// The frame's width and height in pixels.
    let size: SIMD2<Int>

    /// Decals' depth bias: `r_offsetFactor` (x) and `r_offsetUnits` (y).
    let polygonOffset: SIMD2<Float>
}

extension ResolvedDraw {
    /// Records a run of passes into a render encoder, clearing the views that begin among them.
    ///
    /// Each view in `views` is cleared before the first pass whose index reaches its ``PlannedView/firstDraw``;
    /// those left after the last pass, which begin where the frame ends, are cleared at the end. The encoder's
    /// viewport and scissor are set from each pass's view as it changes.
    ///
    /// - Parameters:
    ///   - draws: The passes, with their indices in the plan.
    ///   - views: The views to clear, as indices of ``PassLayout/views``.
    ///   - layout: What every piece shares.
    ///   - encoder: The render encoder, begun; it is not ended.
    ///   - arguments: The argument table to bind with.
    static func record(
        _ draws: ArraySlice<ResolvedDraw>, views: Range<Int>, layout: PassLayout,
        encoder: any MTL4RenderCommandEncoder, arguments: any MTL4ArgumentTable
    ) {
        // The stage kernel's outputs are read as vertices, and films' frames as texels.
        encoder.barrier(afterQueueStages: [.dispatch, .blit], beforeStages: [.vertex, .fragment])
        encoder.setFrontFacing(Calibration.frontFacing)
        let size = layout.size
        // nil is 2D's whole screen; every pass sets its own rectangle when it differs from the last.
        var placedView: Int?? = .none
        var placedRange = Calibration.DepthRange.full
        func place(_ view: Int?, depthRange: Calibration.DepthRange = .full) {
            guard placedView != .some(view) || placedRange != depthRange else { return }
            placedView = .some(view)
            placedRange = depthRange
            let rectangle = view.map { layout.views[$0].viewport } ?? SIMD4(0, 0, size.x, size.y)
            let x = min(max(rectangle.x, 0), size.x)
            let y = min(max(rectangle.y, 0), size.y)
            encoder.setViewport(
                Calibration.viewport(
                    x: rectangle.x, y: rectangle.y, width: rectangle.z, height: rectangle.w, depthRange: depthRange))
            encoder.setScissorRect(
                MTLScissorRect(
                    x: x, y: y, width: max(min(rectangle.x + rectangle.z, size.x) - x, 0),
                    height: max(min(rectangle.y + rectangle.w, size.y) - y, 0)))
        }
        var nextView = views.lowerBound
        func clearViews(through drawIndex: Int) {
            while nextView < views.upperBound, layout.views[nextView].firstDraw <= drawIndex {
                place(nextView)
                layout.viewClear.encode(into: encoder, clearsColour: layout.views[nextView].clearsColour)
                nextView += 1
            }
        }
        for (drawIndex, draw) in zip(draws.indices, draws) {
            clearViews(through: drawIndex)
            place(draw.view, depthRange: draw.depthRange)
            arguments.setAddress(draw.outputs, index: 0)
            arguments.setAddress(draw.uniforms, index: 1)
            arguments.setAddress(draw.windows.0, index: 2)
            arguments.setAddress(draw.windows.1, index: 3)
            arguments.setTexture(draw.textures.0, index: 0)
            arguments.setSamplerState(draw.samplers.0, index: 0)
            arguments.setTexture(draw.textures.1, index: 1)
            arguments.setSamplerState(draw.samplers.1, index: 1)
            encoder.setArgumentTable(arguments, stages: [.vertex, .fragment])
            encoder.setRenderPipelineState(draw.pipeline)
            encoder.setDepthStencilState(draw.depthState)
            encoder.setCullMode(draw.cullMode)
            if draw.hasPolygonOffset {
                encoder.setDepthBias(layout.polygonOffset.y, slopeScale: layout.polygonOffset.x, clamp: 0)
            } else {
                encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
            }
            if let offset = draw.visibilityOffset { encoder.setVisibilityResultMode(.boolean, offset: offset) }
            if draw.primitive == .triangleEdges { encoder.setTriangleFillMode(.lines) }
            encoder.drawIndexedPrimitives(
                primitiveType: draw.primitive == .lines ? .line : .triangle, indexCount: draw.indexCount,
                indexType: .uint32, indexBuffer: draw.indices,
                indexBufferLength: draw.indexCount * MemoryLayout<UInt32>.stride)
            if draw.primitive == .triangleEdges { encoder.setTriangleFillMode(.fill) }
            if draw.visibilityOffset != nil { encoder.setVisibilityResultMode(.disabled, offset: 0) }
        }
        clearViews(through: Int.max)
    }
}
