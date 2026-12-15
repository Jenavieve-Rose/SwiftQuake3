// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import simd

@testable import Quake3MetalRenderer

/// One draw of a stage over the whole target of a ``MaterialDrawHarness``.
///
/// ```swift
/// let draw = MaterialDraw(key: PipelineKey(), depth: 0.5, colour: SIMD4(1, 0, 0, 1))
/// ```
struct MaterialDraw {
    /// The stage's pipeline key.
    var key: PipelineKey

    /// A Boolean value that indicates whether the stage writes depth.
    var writesDepth = false

    /// How the stage tests depth.
    var depthTest = DepthTest.lessOrEqual

    /// Which faces are hidden.
    var culling = MaterialDefinition.Culling.none

    /// A Boolean value that indicates whether the triangle goes round clockwise on the screen, Quake's front.
    var isClockwise = true

    /// The depth of every vertex, 0 nearest to 1 farthest.
    var depth: Float

    /// The colour and alpha of every vertex.
    var colour: SIMD4<Float>

    /// The first texture's coordinates at every vertex.
    var texture = SIMD2<Float>.zero

    /// Returns the three corners of a triangle that covers the whole target.
    ///
    /// Clip space is the world here: the corners are at (−1, −1), (−1, 3) and (3, −1), which go round clockwise on
    /// the screen, or in the other order.
    ///
    /// - Returns: The corners.
    func corners() -> [MaterialVertex] {
        let points: [SIMD2<Float>] = isClockwise ? [[-1, -1], [-1, 3], [3, -1]] : [[-1, -1], [3, -1], [-1, 3]]
        return points.map { MaterialVertex(position: SIMD3($0, depth), texture0: texture, colour: colour) }
    }
}

/// A 4 × 4 target with depth that draws material stages through ``MaterialPipelines``, for checking what each
/// pipeline, depth state and cull mode does to a pixel.
///
/// Both textures are 1 × 1, so a stage's colour is its vertices' colour times the first texture's texel, with the
/// second texture's texel combined as the key says.
///
/// ```swift
/// let harness = try MaterialDrawHarness(renderer: renderer, second: SIMD4(128, 64, 255, 255))
/// let pixel = try harness.render([draw], clear: SIMD4(0, 0, 0, 1))
/// ```
final class MaterialDrawHarness {
    /// The target's width and height in pixels.
    static let size = 4

    /// The most corners one render draws.
    static let vertexCapacity = 96

    /// The renderer whose queue runs the draws.
    let renderer: MetalRenderer

    /// The pipelines and depth states.
    let pipelines: MaterialPipelines

    /// The colour target, shared so the CPU can read it.
    private let colour: any MTLTexture

    /// The depth target.
    private let depth: any MTLTexture

    /// The corners of every draw, one after another.
    private let vertices: any MTLBuffer

    /// The identity matrix: clip space is the world.
    private let uniforms: any MTLBuffer

    /// The bindings of every draw.
    private let arguments: any MTL4ArgumentTable

    /// The residency set of the buffers and textures.
    private let residency: any MTLResidencySet

    /// The allocator the command buffer records into.
    private let allocator: any MTL4CommandAllocator

    /// The command buffer each render records.
    private let commandBuffer: any MTL4CommandBuffer

    /// The event the queue signals after each render.
    private let finished: any MTLSharedEvent

    /// The number of renders committed.
    private var submissions: UInt64 = 0

    /// Makes the targets, the two textures and the bindings.
    ///
    /// - Parameters:
    ///   - renderer: The renderer to draw with.
    ///   - first: The first texture's texel, red, green, blue and alpha.
    ///   - second: The second texture's texel.
    ///   - firstPage: The first texture's texels, a square top row first, in place of `first`; sampled nearest.
    ///   - firstWindow: Where the first texture lies in `firstPage`.
    /// - Throws: `EngineError` or Metal's error when something can't be made.
    init(
        renderer: MetalRenderer, first: SIMD4<UInt8> = [255, 255, 255, 255], second: SIMD4<UInt8>,
        firstPage: [SIMD4<UInt8>]? = nil, firstWindow: TextureWindow = .identity
    ) throws {
        self.renderer = renderer
        let device = renderer.device
        pipelines = try MaterialPipelines(renderer: renderer)
        colour = try Self.texture(device, size: Self.size, format: .rgba8Unorm, usage: .renderTarget)
        depth = try Self.texture(device, size: Self.size, format: .depth32Float, usage: .renderTarget)
        let textures = try [firstPage ?? [first], [second]].map { texels in
            let side = Int(Double(texels.count).squareRoot())
            let texture = try Self.texture(device, size: side, format: .rgba8Unorm, usage: .shaderRead)
            let bytes = texels.flatMap { [$0.x, $0.y, $0.z, $0.w] }
            bytes.withUnsafeBytes { buffer in
                if let base = buffer.baseAddress {
                    unsafe texture.replace(
                        region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: base,
                        bytesPerRow: side * 4)
                }
            }
            return texture
        }
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.supportArgumentBuffers = true
        guard
            let vertices = device.makeBuffer(
                length: Self.vertexCapacity * MemoryLayout<MaterialVertex>.stride, options: .storageModeShared),
            let uniforms = device.makeBuffer(
                length: MemoryLayout<MaterialUniforms>.stride, options: .storageModeShared),
            let window = device.makeBuffer(
                length: 2 * MemoryLayout<TextureWindow>.stride, options: .storageModeShared),
            let sampler = device.makeSamplerState(descriptor: samplerDescriptor),
            let finished = device.makeSharedEvent(), let commandBuffer = device.makeCommandBuffer()
        else { throw EngineError.fatal("Couldn't make the harness's buffers") }
        unsafe uniforms.contents().storeBytes(
            of: MaterialUniforms(clipFromWorld: matrix_identity_float4x4), as: MaterialUniforms.self)
        unsafe window.contents().storeBytes(of: firstWindow, as: TextureWindow.self)
        unsafe window.contents().storeBytes(
            of: TextureWindow.identity, toByteOffset: MemoryLayout<TextureWindow>.stride, as: TextureWindow.self)
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = 4
        table.maxTextureBindCount = 2
        table.maxSamplerStateBindCount = 2
        arguments = try device.makeArgumentTable(descriptor: table)
        arguments.setAddress(vertices.gpuAddress, index: 0)
        arguments.setAddress(uniforms.gpuAddress, index: 1)
        arguments.setAddress(window.gpuAddress, index: 2)
        arguments.setAddress(window.gpuAddress + UInt64(MemoryLayout<TextureWindow>.stride), index: 3)
        for (index, texture) in textures.enumerated() {
            arguments.setTexture(texture.gpuResourceID, index: index)
            arguments.setSamplerState(sampler.gpuResourceID, index: index)
        }
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations([vertices, uniforms, window, colour, depth] + textures)
        residency.commit()
        renderer.queue.addResidencySet(residency)
        allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        self.vertices = vertices
        self.uniforms = uniforms
        self.finished = finished
        self.commandBuffer = commandBuffer
    }

    deinit {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        renderer.queue.removeResidencySet(residency)
    }

    /// Draws stages in order over a cleared target and returns the pixel at (1, 1).
    ///
    /// The target starts at `clear` with depth 1. Each draw's pipeline is compiled first if it is new.
    ///
    /// - Parameters:
    ///   - draws: The stages, first to last.
    ///   - clear: The colour the target starts as, each channel 0 to 1.
    /// - Returns: The pixel's red, green, blue and alpha.
    /// - Throws: `EngineError` when a pipeline doesn't compile or the GPU doesn't finish.
    func render(_ draws: [MaterialDraw], clear: SIMD4<Double>) throws -> SIMD4<UInt8> {
        try pipelines.prepare(draws.map(\.key))
        let corners = draws.flatMap { $0.corners() }
        precondition(corners.count <= Self.vertexCapacity)
        corners.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe vertices.contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: clear.x, green: clear.y, blue: clear.z, alpha: clear.w)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = Calibration.clearDepth
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        submissions += 1
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the harness's pass")
        }
        encoder.setArgumentTable(arguments, stages: [.vertex, .fragment])
        encoder.setFrontFacing(Calibration.frontFacing)
        for (index, draw) in draws.enumerated() {
            guard let pipeline = pipelines[draw.key] else { throw EngineError.fatal("No pipeline for \(draw.key)") }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(pipelines.depthState(writesDepth: draw.writesDepth, test: draw.depthTest))
            encoder.setCullMode(Calibration.cullMode(for: draw.culling, isMirror: false))
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: index * 3, vertexCount: 3)
        }
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: submissions)
        guard finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the harness's draws")
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                unsafe colour.getBytes(base, bytesPerRow: 4, from: MTLRegionMake2D(1, 1, 1, 1), mipmapLevel: 0)
            }
        }
        return SIMD4(pixel[0], pixel[1], pixel[2], pixel[3])
    }

    /// Makes a square shared texture.
    ///
    /// - Parameters:
    ///   - device: The device.
    ///   - size: The width and height in pixels.
    ///   - format: The pixel format.
    ///   - usage: What it is used for.
    /// - Returns: The texture.
    /// - Throws: `EngineError.fatal` when the device can't make it.
    private static func texture(
        _ device: any MTLDevice, size: Int, format: MTLPixelFormat, usage: MTLTextureUsage
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size, height: size, mipmapped: false)
        descriptor.storageMode = format == .depth32Float ? .private : .shared
        descriptor.usage = usage
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(size) × \(size) texture")
        }
        return texture
    }
}
