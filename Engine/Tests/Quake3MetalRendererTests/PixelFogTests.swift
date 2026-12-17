// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// Per-pixel fog on the GPU (14F.2, the GPU half of T14F.2): `materialFogFragment` gives each pixel the density
/// the Swift reference gives its point.
///
/// One triangle covers a 64 × 64 target, with clip space as its batch's space, so each pixel's point is its
/// centre. The fog's vectors put a fog surface across the middle of the target with the viewer outside, so the
/// density rises across the picture and is zero above the surface: the case id's vertex fog smeared.
@Suite("Per-pixel fog", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct PixelFogTests {
    /// The target's width and height in pixels.
    static let size = 64

    /// The fog the triangle is in: s from 0.01 to 0.11 across the target, a surface across the target at
    /// y = −1/6 with the fog below it, 10 units deep at the bottom edge, and the viewer 2 units outside.
    static let fog: FogVectors = {
        var fog = FogVectors(
            colour: [255, 255, 255, 255], distanceScale: 1, surface: nil, orientation: .world(viewOrigin: .zero),
            viewOrigin: .zero, viewAxis: .identity)
        fog.distance = SIMD4(0.04, 0.01, 0, 0.06)
        fog.depth = SIMD4(0, -12, 0, -2)
        fog.eyeDepth = -2
        return fog
    }()

    @Test("Each pixel's fog density is the reference's", arguments: [PixelFog.pass, .modulateRGB])
    func matchesReference(fade: PixelFog) throws {
        let target = try PixelFogTarget()
        let key =
            fade == .pass
            ? PipelineKey.pixelFogPass : PipelineKey(sourceBlend: .one, destinationBlend: .one, pixelFog: fade)
        let pixels = try target.render(fog: Self.fog, key: key)
        var largest: Float = 0
        var offStep = 0
        var fogged = 0
        var clear = 0
        for row in 0..<Self.size {
            for column in 0..<Self.size {
                let point = Vector3(
                    (Float(column) + 0.5) / Float(Self.size) * 2 - 1, 1 - (Float(row) + 0.5) / Float(Self.size) * 2,
                    0.5)
                let coordinates = Self.fog.pixelCoordinates(fromLinear: Self.fog.linearCoordinates(of: point))
                let density = FogTable.factor(s: coordinates.x, t: coordinates.y)
                // The fog pass draws white times the density over black; a fading additive stage, white faded.
                let expected = fade == .pass ? density : 1 - density
                let shown = Float(pixels[row * Self.size + column]) / 255
                let difference = abs(shown - expected)
                largest = max(largest, difference)
                if difference > 1.5 / 255 { offStep += 1 }
                if density > 0 { fogged += 1 } else { clear += 1 }
            }
        }
        // A pixel whose point lies on one of the table's steps can land on either side of it; no more than that.
        #expect(largest <= 0.07, "largest difference \(largest)")
        #expect(offStep <= Self.size * Self.size / 100, "\(offStep) pixels off by more than a rounding")
        #expect(fogged > 1_000 && clear > 500, "fogged \(fogged), clear \(clear)")
    }
}

/// A 64 × 64 target that draws one fogged triangle with a ``MaterialPipelines`` pipeline and reads back the red
/// channel.
///
/// ```swift
/// let pixels = try PixelFogTarget().render(fog: fog, key: .pixelFogPass)
/// ```
final class PixelFogTarget {
    /// The renderer whose device, compiler and queue draw.
    let renderer: MetalRenderer

    /// The pipelines, compiling per-pixel fog's variants.
    let pipelines: MaterialPipelines

    /// The stage kernel, whose tables hold the fog's densities.
    let kernel: StageKernel

    /// The target, shared so it can be read back.
    private let colour: any MTLTexture

    /// The buffers: three vertices, the uniforms, two texture windows and the stage program, in that order.
    private let buffers: [any MTLBuffer]

    /// The draw's arguments.
    private let arguments: any MTL4ArgumentTable

    /// Everything the draw uses, resident on the queue.
    private let residency: any MTLResidencySet

    /// Makes the target, its buffers, a white texture for both slots and the pipelines.
    ///
    /// - Throws: `EngineError.fatal` when Metal can't make one of them.
    init() throws {
        let device = try #require(GPUSupport.device)
        renderer = try MetalRenderer(
            device: device, surface: try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1)))
        pipelines = try MaterialPipelines(renderer: renderer)
        try pipelines.setCompilesPixelFog(true)
        kernel = try StageKernel(renderer: renderer)
        let size = PixelFogTests.size
        let target = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: MaterialPipelines.colourFormat, width: size, height: size, mipmapped: false)
        target.storageMode = .shared
        target.usage = .renderTarget
        let white = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        white.storageMode = .shared
        white.usage = .shaderRead
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.supportArgumentBuffers = true
        let lengths = [
            3 * MemoryLayout<MaterialVertex>.stride, MemoryLayout<MaterialUniforms>.stride,
            2 * MemoryLayout<TextureWindow>.stride, MemoryLayout<StageProgram>.stride,
        ]
        guard let colour = device.makeTexture(descriptor: target), let texture = device.makeTexture(descriptor: white),
            let sampler = device.makeSamplerState(descriptor: samplerDescriptor)
        else { throw EngineError.fatal("Couldn't make the target") }
        buffers = try lengths.map { length in
            guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else {
                throw EngineError.fatal("Couldn't make a buffer of \(length) bytes")
            }
            return buffer
        }
        let texel: [UInt8] = [255, 255, 255, 255]
        texel.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe texture.replace(
                    region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: base, bytesPerRow: 4)
            }
        }
        unsafe buffers[1].contents().storeBytes(
            of: MaterialUniforms(clipFromWorld: matrix_identity_float4x4), as: MaterialUniforms.self)
        unsafe buffers[2].contents().storeBytes(of: TextureWindow.identity, as: TextureWindow.self)
        unsafe buffers[2].contents().storeBytes(
            of: TextureWindow.identity, toByteOffset: MemoryLayout<TextureWindow>.stride, as: TextureWindow.self)
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = 6
        table.maxTextureBindCount = 2
        table.maxSamplerStateBindCount = 2
        arguments = try device.makeArgumentTable(descriptor: table)
        arguments.setAddress(buffers[0].gpuAddress, index: 0)
        arguments.setAddress(buffers[1].gpuAddress, index: 1)
        arguments.setAddress(buffers[2].gpuAddress, index: 2)
        arguments.setAddress(buffers[2].gpuAddress + UInt64(MemoryLayout<TextureWindow>.stride), index: 3)
        arguments.setAddress(buffers[3].gpuAddress, index: 4)
        arguments.setAddress(kernel.tables.gpuAddress, index: 5)
        for index in 0..<2 {
            arguments.setTexture(texture.gpuResourceID, index: index)
            arguments.setSamplerState(sampler.gpuResourceID, index: index)
        }
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations(buffers + [colour, texture, kernel.tables])
        residency.commit()
        renderer.queue.addResidencySet(residency)
        self.colour = colour
    }

    deinit {
        renderer.queue.removeResidencySet(residency)
    }

    /// Draws a white triangle over the whole target, cleared to black, in a fog, and returns each pixel's red.
    ///
    /// - Parameters:
    ///   - fog: The fog, whose vectors are for clip space.
    ///   - key: The pipeline: the per-pixel fog pass, or a stage with a per-pixel fade.
    /// - Returns: The red bytes, row by row from the top.
    /// - Throws: `EngineError.fatal` when the GPU fails.
    func render(fog: FogVectors, key: PipelineKey) throws -> [UInt8] {
        try pipelines.prepare([key])
        guard let pipeline = pipelines[key] else { throw EngineError.fatal("No pipeline for \(key)") }
        var program = StageProgram.fogPass(
            fog: fog, scene: StageScene(time: 0, identityLight: 1, viewOrigin: .zero), vertexCount: 3)
        program.fogPerPixel = 1
        unsafe buffers[3].contents().storeBytes(of: program, as: StageProgram.self)
        let corners: [SIMD2<Float>] = [[-1, -1], [-1, 3], [3, -1]]
        let vertices = corners.map {
            MaterialVertex(position: SIMD3($0, 0.5), texture0: .zero, colour: SIMD4(repeating: 1))
        }
        vertices.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe buffers[0].contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
        let device = renderer.device
        let allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        guard let commandBuffer = device.makeCommandBuffer(), let finished = device.makeSharedEvent() else {
            throw EngineError.fatal("Couldn't make a command buffer")
        }
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        commandBuffer.beginCommandBuffer(allocator: allocator)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the pass")
        }
        encoder.setArgumentTable(arguments, stages: [.vertex, .fragment])
        encoder.setFrontFacing(Calibration.frontFacing)
        encoder.setRenderPipelineState(pipeline)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: 1)
        guard finished.wait(untilSignaledValue: 1, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish")
        }
        let size = PixelFogTests.size
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        bytes.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                unsafe colour.getBytes(
                    base, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
        }
        return stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }
    }
}
