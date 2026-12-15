// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The GPU's copies of the registry's textures (chunk 9.3): every level arrives intact, and samplers follow id's
/// filters.
@Suite("Texture cache", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct TextureCacheTests {
    /// Makes a renderer over a 1×1 offscreen surface.
    ///
    /// - Returns: The renderer.
    /// - Throws: `EngineError` when the setup fails.
    private func makeRenderer() throws -> MetalRenderer {
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1))
        return try MetalRenderer(device: device, surface: surface)
    }

    /// Returns a level of a private texture, copied back to the CPU.
    ///
    /// - Parameters:
    ///   - texture: The texture.
    ///   - level: The mipmap level.
    ///   - renderer: The renderer whose queue copies it.
    /// - Returns: The texels, rows top first.
    /// - Throws: An expectation's error when Metal can't make what the copy needs.
    private func readBack(_ texture: any MTLTexture, level: Int, renderer: MetalRenderer) throws -> [UInt8] {
        let device = renderer.device
        let width = max(texture.width >> level, 1)
        let height = max(texture.height >> level, 1)
        let buffer = try #require(device.makeBuffer(length: width * height * 4, options: .storageModeShared))
        let allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        let commandBuffer = try #require(device.makeCommandBuffer())
        let finished = try #require(device.makeSharedEvent())
        let residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations([buffer, texture])
        residency.commit()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        commandBuffer.useResidencySet(residency)
        let encoder = try #require(commandBuffer.makeComputeCommandEncoder())
        encoder.copy(
            sourceTexture: texture, sourceSlice: 0, sourceLevel: level, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1), destinationBuffer: buffer,
            destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: 1)
        #expect(finished.wait(untilSignaledValue: 1, timeoutMS: MetalRenderer.gpuTimeout))
        return unsafe Array(UnsafeRawBufferPointer(start: buffer.contents(), count: width * height * 4))
    }

    @Test("Every level of every texture reaches the GPU as the registry made it")
    func levelsArriveIntact() throws {
        let renderer = try makeRenderer()
        let cache = try TextureCache(renderer: renderer)
        var registry = try TextureRegistry(settings: TextureSettings(), assets: nil)
        let wall = try registry.create(
            "wall", image: TextureReplay.pattern(width: 12, height: 6, seed: 3, isOpaque: false), isMipmapped: true,
            allowsPicmip: false, wrap: .repeat)
        let uploads = registry.takePendingUploads()
        try cache.upload(uploads)
        for (handle, upload) in uploads {
            let texture = try #require(cache[handle])
            #expect(texture.mipmapLevelCount == upload.levels.count)
            #expect(texture.storageMode == .private)
            for (level, image) in upload.levels.enumerated() {
                #expect(try readBack(texture, level: level, renderer: renderer) == image.pixels, "\(handle) \(level)")
            }
        }
        #expect(try #require(cache[wall]).swizzle.alpha == .alpha)
        #expect(try #require(cache[registry.builtIn.white]).swizzle.alpha == .one)
        #expect(cache[TextureHandle(rawValue: uploads.count)] == nil)
        cache.removeAll()
        #expect(cache[wall] == nil)
    }

    @Test("Mipmapped textures follow the mode; others are linear; clamped edges stretch")
    func samplersFollowFilters() {
        let trilinear = TextureSamplers.descriptor(mode: .linearMipmapLinear, wrap: .repeat, hasWhiteBorder: false)
        #expect(trilinear.minFilter == .linear && trilinear.magFilter == .linear && trilinear.mipFilter == .linear)
        #expect(trilinear.sAddressMode == .repeat && trilinear.supportArgumentBuffers)
        let nearest = TextureSamplers.descriptor(mode: .nearestMipmapNearest, wrap: .clamp, hasWhiteBorder: false)
        #expect(nearest.minFilter == .nearest && nearest.magFilter == .nearest && nearest.mipFilter == .nearest)
        #expect(nearest.tAddressMode == TextureSamplers.clampAddressMode)
        let base = TextureSamplers.descriptor(mode: .nearest, wrap: .repeat, hasWhiteBorder: false)
        #expect(base.mipFilter == .notMipmapped && base.magFilter == .nearest)
        let flat = TextureSamplers.descriptor(mode: nil, wrap: .clamp, hasWhiteBorder: true)
        #expect(flat.minFilter == .linear && flat.mipFilter == .notMipmapped && flat.borderColor == .opaqueWhite)
    }
}
