// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation

/// A small scene that proves ``Calibration``: flat objects drawn with its axes, depth, winding and texture
/// origin, read back pixel by pixel (chunk 9.2, test T9.1).
///
/// Each object writes its number into a 32-bit identifier target and the calibration image's texels into a
/// colour target, so a test can see exactly which object covers each pixel and which part of the image is
/// where. Everything is made once, in the initializer, on the renderer's device and queue: the pipelines, the
/// depth state, the targets, the image, and buffers for up to ``vertexCapacity`` corners. A render is
/// committed on its own and waited for; it is a check, not part of the frame loop.
///
/// ```swift
/// let scene = try CalibrationScene(renderer: renderer, size: PixelSize(width: 64, height: 64), image: image)
/// let picture = try scene.render(objects, clipFromObject: matrix, viewport: viewport)
/// ```
final class CalibrationScene {
    /// The most corners one render can draw.
    static let vertexCapacity = 1_024

    /// The pixel format of the identifier target: one 32-bit unsigned number per pixel.
    static let identifierFormat = MTLPixelFormat.r32Uint

    /// The pixel format of the colour target: 8-bit red, green, blue and alpha.
    static let colourFormat = MTLPixelFormat.rgba8Unorm

    /// The size of the targets.
    let size: PixelSize

    /// The renderer whose device and queue the scene uses.
    let renderer: MetalRenderer

    /// The pipeline of `calibrationVertex` and `calibrationFragment`.
    let pipeline: any MTLRenderPipelineState

    /// The pipeline of `calibrationLayout`.
    let layoutPipeline: any MTLComputePipelineState

    /// The depth test: ``Calibration/depthCompare``, writing depth.
    let depthState: any MTLDepthStencilState

    /// The table that binds the vertex buffer, the uniforms and the image.
    let arguments: any MTL4ArgumentTable

    /// The corners of the current render, shared with the CPU.
    let vertices: any MTLBuffer

    /// The current render's ``CalibrationUniforms``, shared with the CPU.
    let uniforms: any MTLBuffer

    /// The nine values `calibrationLayout` writes, shared with the CPU.
    let layoutReport: any MTLBuffer

    /// The colour target, which the CPU reads back.
    let colours: any MTLTexture

    /// The identifier target, which the CPU reads back.
    let identifiers: any MTLTexture

    /// The depth target, which lives only inside the render pass.
    let depth: any MTLTexture

    /// The calibration image the objects are textured with.
    let image: any MTLTexture

    /// The residency set that holds every buffer and texture above.
    let residency: any MTLResidencySet

    /// The allocator the scene's command buffer records into.
    let allocator: any MTL4CommandAllocator

    /// The command buffer each render or layout report is recorded into.
    let commandBuffer: any MTL4CommandBuffer

    /// The event the queue signals when a render is finished.
    let finished: any MTLSharedEvent

    /// The number of renders and layout reports committed.
    var submissions: UInt64 = 0

    /// Sets up a scene of the given size on the renderer's device.
    ///
    /// - Parameters:
    ///   - renderer: The renderer whose device, library, compiler and queue the scene uses.
    ///   - size: The size of the targets in pixels.
    ///   - image: The image the objects are textured with.
    /// - Throws: `EngineError.fatal` when any part of the setup fails.
    init(renderer: MetalRenderer, size: PixelSize, image: ImageData) throws(EngineError) {
        self.renderer = renderer
        self.size = size
        let device = renderer.device
        do {
            pipeline = try renderer.compiler.makeRenderPipelineState(descriptor: Self.pipelineDescriptor(renderer))
            layoutPipeline = try renderer.compiler.makeComputePipelineState(
                descriptor: Self.layoutDescriptor(renderer))
            let table = MTL4ArgumentTableDescriptor()
            table.label = "Calibration"
            table.maxBufferBindCount = 2
            table.maxTextureBindCount = 1
            arguments = try device.makeArgumentTable(descriptor: table)
            residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
            allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        } catch {
            throw EngineError.fatal("Couldn't set up the calibration scene: \(error)")
        }
        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = Calibration.depthCompare
        depthDescriptor.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor),
            let commandBuffer = device.makeCommandBuffer(),
            let finished = device.makeSharedEvent(),
            let vertices = device.makeBuffer(
                length: Self.vertexCapacity * MemoryLayout<CalibrationVertex>.stride, options: .storageModeShared),
            let uniforms = device.makeBuffer(
                length: MemoryLayout<CalibrationUniforms>.stride, options: .storageModeShared),
            let layoutReport = device.makeBuffer(length: 9 * MemoryLayout<UInt32>.size, options: .storageModeShared)
        else {
            throw EngineError.fatal("Couldn't make the calibration scene's buffers")
        }
        self.depthState = depthState
        self.commandBuffer = commandBuffer
        self.finished = finished
        self.vertices = vertices
        self.uniforms = uniforms
        self.layoutReport = layoutReport
        colours = try Self.makeTexture(device, size, Self.colourFormat, .shared)
        identifiers = try Self.makeTexture(device, size, Self.identifierFormat, .shared)
        depth = try Self.makeTexture(device, size, .depth32Float, .memoryless)
        self.image = try Self.makeTexture(
            device, PixelSize(width: image.width, height: image.height), .rgba8Unorm, .shared, usage: .shaderRead)
        Calibration.upload(image, into: self.image)
        arguments.setAddress(vertices.gpuAddress, index: 0)
        arguments.setAddress(uniforms.gpuAddress, index: 1)
        arguments.setTexture(self.image.gpuResourceID, index: 0)
        residency.addAllocations([vertices, uniforms, layoutReport, colours, identifiers, self.image])
        residency.commit()
        renderer.queue.addResidencySet(residency)
    }

    deinit {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        renderer.queue.removeResidencySet(residency)
    }

    /// Returns the description of the scene's render pipeline.
    ///
    /// - Parameter renderer: The renderer whose library holds the functions.
    /// - Returns: The pipeline description: two colour attachments, colour then identifier.
    private static func pipelineDescriptor(_ renderer: MetalRenderer) -> MTL4RenderPipelineDescriptor {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.name = "calibrationVertex"
        vertexFunction.library = renderer.library
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.name = "calibrationFragment"
        fragmentFunction.library = renderer.library
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "Calibration"
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colourFormat
        descriptor.colorAttachments[1].pixelFormat = identifierFormat
        return descriptor
    }

    /// Returns the description of the layout report's compute pipeline.
    ///
    /// - Parameter renderer: The renderer whose library holds `calibrationLayout`.
    /// - Returns: The pipeline description.
    private static func layoutDescriptor(_ renderer: MetalRenderer) -> MTL4ComputePipelineDescriptor {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = "calibrationLayout"
        function.library = renderer.library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.label = "Calibration layout"
        descriptor.computeFunctionDescriptor = function
        return descriptor
    }

    /// Makes one of the scene's textures.
    ///
    /// - Parameters:
    ///   - device: The device to make it on.
    ///   - size: Its size.
    ///   - format: Its pixel format.
    ///   - storage: Its storage mode: shared for what the CPU reads or writes, memoryless for depth.
    ///   - usage: What it is used for; a render target unless stated.
    /// - Returns: The texture.
    /// - Throws: `EngineError.fatal` when the device can't make it.
    private static func makeTexture(
        _ device: any MTLDevice, _ size: PixelSize, _ format: MTLPixelFormat, _ storage: MTLStorageMode,
        usage: MTLTextureUsage = .renderTarget
    ) throws(EngineError) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size.width, height: size.height, mipmapped: false)
        descriptor.storageMode = storage
        descriptor.usage = usage
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a calibration texture")
        }
        return texture
    }
}
