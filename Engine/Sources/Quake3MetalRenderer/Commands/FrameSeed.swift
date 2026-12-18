// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The pipeline that starts a multisampled render pass from the latest picture.
///
/// With multisampling the samples live only in tile memory (``RenderTargets/samples``), so each render pass begins
/// with them undefined. id's frames start from the last one's picture: 3D views clear only depth unless
/// `r_fastsky` is set, and 2D draws over what is there. Each pass therefore draws one triangle over the whole
/// target (`Shaders/FrameSeed.metal`) that copies ``RenderTargets/frame`` into every sample, then resolves into the
/// other frame texture as it ends. Edges carried over from the last frame lose their antialiasing, which the
/// frame's own drawing restores wherever it draws.
///
/// ``FrameEncoder`` makes one with itself and again when the number of samples changes; without multisampling it
/// holds no pipeline and encodes nothing.
///
/// ```swift
/// seed.encode(into: encoder, targets: renderer.targets)
/// ```
struct FrameSeed {
    /// The texture's index in the argument table and in the fragment function's parameters.
    static let frameTextureIndex = 0

    /// The pipeline that draws the triangle, or `nil` without multisampling.
    let pipeline: (any MTLRenderPipelineState)?

    /// Leaves depth and stencil as they are: depth is tested always and never written.
    let depthState: any MTLDepthStencilState

    /// The argument table the fragment stage reads the frame texture from.
    let arguments: any MTL4ArgumentTable

    /// Creates the pipeline, the depth state and the table, for the renderer's current number of samples.
    ///
    /// - Parameter renderer: The renderer, whose compiler, library, device and number of samples are used.
    /// - Throws: `EngineError.fatal` when Metal can't make one of them.
    init(renderer: MetalRenderer) throws(EngineError) {
        let tableDescriptor = MTL4ArgumentTableDescriptor()
        tableDescriptor.label = "Frame seed"
        tableDescriptor.maxTextureBindCount = Self.frameTextureIndex + 1
        let depth = MTLDepthStencilDescriptor()
        depth.label = "Frame seed"
        depth.depthCompareFunction = .always
        depth.isDepthWriteEnabled = false
        guard let state = renderer.device.makeDepthStencilState(descriptor: depth) else {
            throw EngineError.fatal("Couldn't make the frame seed's depth state")
        }
        depthState = state
        do {
            arguments = try renderer.device.makeArgumentTable(descriptor: tableDescriptor)
        } catch {
            throw EngineError.fatal("Couldn't make the frame seed's argument table: \(error)")
        }
        guard renderer.sampleCount > 1 else {
            pipeline = nil
            return
        }
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.name = "frameSeedVertex"
        vertexFunction.library = renderer.library
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.name = "frameSeedFragment"
        fragmentFunction.library = renderer.library
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "Frame seed"
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = MaterialPipelines.colourFormat
        descriptor.rasterSampleCount = renderer.sampleCount
        do {
            pipeline = try renderer.compiler.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't make the frame seed's pipeline: \(error)")
        }
    }

    /// Returns `true` if a run of passes needs the latest picture in its samples; otherwise, `false`.
    ///
    /// The seed keeps what id's colour buffer kept where a frame draws nothing (outside the map, under a 2D
    /// picture with holes). A run whose first pass begins a view that clears the colour of the whole screen
    /// (`r_fastsky` on a full-screen world view) overwrites every sample before anything reads it, so the seed
    /// would only cost a full-screen draw; the picture is the same without it.
    ///
    /// ```swift
    /// if FrameSeed.isNeeded(for: run, views: layout.views, size: renderer.targets.size) { … }
    /// ```
    ///
    /// - Parameters:
    ///   - run: The run of passes.
    ///   - views: The frame's views, which `run.views` indexes.
    ///   - size: The size of the targets in pixels.
    /// - Returns: `false` when the run's first pass begins a view that clears the whole screen's colour.
    static func isNeeded(for run: PassRun, views: [PlannedView], size: PixelSize) -> Bool {
        guard !run.draws.isEmpty, let first = run.views.first, views.indices.contains(first) else { return true }
        let view = views[first]
        let clearsAll =
            view.clearsColour && view.firstDraw == run.draws.lowerBound && view.viewport.x <= 0
            && view.viewport.y <= 0 && view.viewport.x + view.viewport.z >= size.width
            && view.viewport.y + view.viewport.w >= size.height
        return !clearsAll
    }

    /// Encodes the copy of the latest picture into the samples, first in a pass; nothing without multisampling.
    ///
    /// It waits for the earlier passes' fragment work, which resolved the picture it reads, and leaves the
    /// encoder's viewport and scissor over the whole target.
    ///
    /// - Parameters:
    ///   - encoder: The pass's encoder, begun with ``RenderTargets/attachColour(to:)``; its pipeline, depth state,
    ///     viewport and scissor are changed.
    ///   - targets: The renderer's targets, whose ``RenderTargets/frame`` is read.
    func encode(into encoder: any MTL4RenderCommandEncoder, targets: RenderTargets) {
        guard let pipeline else { return }
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .fragment)
        let size = targets.size
        encoder.setViewport(Calibration.viewport(x: 0, y: 0, width: size.width, height: size.height))
        encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: size.width, height: size.height))
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        arguments.setTexture(targets.frame.gpuResourceID, index: Self.frameTextureIndex)
        encoder.setArgumentTable(arguments, stages: .fragment)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
