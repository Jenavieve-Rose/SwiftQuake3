// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
import Quake3Assets
public import Quake3Foundation

/// The GPU's copies of the registry's textures, and their samplers.
///
/// ``TextureRegistry`` makes each texture's levels; ``upload(_:)`` copies a batch of them into private textures
/// with one command buffer and waits for it, which happens while a map or menu loads, never in a frame. A texture
/// without alpha (``TextureFormat/hasAlpha``) reads alpha as 1, as OpenGL did. Every texture is in the cache's
/// residency set, which the renderer's queue uses. ``removeAll()`` lets the textures go when the renderer
/// restarts.
///
/// ```swift
/// let cache = try TextureCache(renderer: renderer)
/// var registry = try TextureRegistry(settings: settings, assets: assets)
/// try cache.upload(registry.takePendingUploads())
/// let texture = cache[registry.builtIn.white]
/// ```
public final class TextureCache {
    /// The renderer whose device and queue the cache uses.
    let renderer: MetalRenderer

    /// The sampler of every filter and edge, at the anisotropy ``setMaximumAnisotropy(_:)`` set last.
    private(set) var samplers: TextureSamplers

    /// The textures by handle; `nil` for a handle whose levels haven't been uploaded.
    var textures: [(any MTLTexture)?] = []

    /// The set that keeps every texture resident.
    let residency: any MTLResidencySet

    /// Each handle's ``TextureWindow``, indexed by handle: the identity but for lightmaps in an atlas page.
    let windows: any MTLBuffer

    /// Cinematic textures a new size replaced, each kept until the GPU has finished the frame numbered with it.
    ///
    /// Metal 4 command buffers don't keep their resources alive, so a texture a frame in flight samples must
    /// outlive the replacement (``prepareScratch(_:width:height:frame:)``).
    var retired: [(texture: any MTLTexture, frame: UInt64)] = []

    /// The allocator of the cache's command buffer.
    private let allocator: any MTL4CommandAllocator

    /// The command buffer that copies levels.
    private let commandBuffer: any MTL4CommandBuffer

    /// The event the queue signals when a batch is copied.
    private let finished: any MTLSharedEvent

    /// The number of batches sent, which is the value ``finished`` reaches when the last is done.
    private var submissions: UInt64 = 0

    /// Creates an empty cache and its samplers.
    ///
    /// - Parameter renderer: The renderer.
    /// - Throws: `EngineError.fatal` when Metal can't make the cache's objects.
    public init(renderer: MetalRenderer) throws(EngineError) {
        self.renderer = renderer
        let device = renderer.device
        samplers = try TextureSamplers(device: device)
        do {
            residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
            allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
        } catch {
            throw EngineError.fatal("Couldn't set up the texture cache: \(error)")
        }
        guard let commandBuffer = device.makeCommandBuffer(), let finished = device.makeSharedEvent() else {
            throw EngineError.fatal("Couldn't make the texture cache's command buffer")
        }
        let length = TextureRegistry.maximumCount * MemoryLayout<TextureWindow>.stride
        guard let windows = device.makeBuffer(length: length, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make the texture cache's windows")
        }
        windows.label = "Texture windows"
        self.commandBuffer = commandBuffer
        self.finished = finished
        self.windows = windows
        renderer.queue.addResidencySet(residency)
        removeAll()
    }

    /// Makes the samplers again when the anisotropy of mipmapped textures changes.
    ///
    /// The scene renderer calls it as a registration begins, when no frame the GPU hasn't finished uses the old
    /// samplers (``MetalSceneRenderer/beginRegistration()`` waits for the GPU first).
    ///
    /// - Parameter maximum: The most texels a sample of a mipmapped texture blends along its longer axis, 1 to 16;
    ///   1 is no anisotropic filtering, as in 1.32b.
    /// - Throws: `EngineError.fatal` when Metal can't make a sampler.
    func setMaximumAnisotropy(_ maximum: Int) throws(EngineError) {
        guard maximum != samplers.maximumAnisotropy else { return }
        samplers = try TextureSamplers(device: renderer.device, maximumAnisotropy: maximum)
    }

    deinit {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        renderer.queue.removeResidencySet(residency)
    }

    /// Accesses a texture by handle, or `nil` when its levels haven't been uploaded.
    ///
    /// - Parameter handle: A handle of the registry the uploads came from.
    public subscript(handle: TextureHandle) -> (any MTLTexture)? {
        textures.indices.contains(handle.rawValue) ? textures[handle.rawValue] : nil
    }

    /// Returns a texture's sampler.
    ///
    /// - Parameters:
    ///   - entry: The texture's entry.
    ///   - mode: The registry's ``TextureRegistry/textureMode``.
    /// - Returns: The sampler, which argument tables can bind.
    public func sampler(for entry: TextureEntry, mode: TextureMode) -> any MTLSamplerState {
        samplers.sampler(for: entry, mode: mode)
    }

    /// The largest side of a lightmap atlas page, in texels: 256 lightmaps of 128 × 128.
    static let atlasSide = 2_048

    /// A Boolean value that indicates whether lightmaps go into atlas pages; `false` gives each a texture of its
    /// own, as id did, which tests compare the atlas with.
    var packsLightmaps = true

    /// Makes textures for a batch of levels and copies the levels into them, then waits for the GPU.
    ///
    /// Lightmaps go into atlas pages (``LightmapAtlas``), and their handles name the page with a window into it;
    /// every other texture is a texture of its own.
    ///
    /// - Parameter uploads: Levels from ``TextureRegistry/takePendingUploads()``.
    /// - Throws: `EngineError.fatal` when Metal can't make a texture or the GPU doesn't finish.
    public func upload(_ uploads: [(TextureHandle, TextureUpload)]) throws(EngineError) {
        guard !uploads.isEmpty else { return }
        let device = renderer.device
        let size = uploads.reduce(0) { total, item in total + item.1.levels.reduce(0) { $0 + $1.pixels.count } }
        guard let staging = device.makeBuffer(length: size, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make a buffer of \(size) bytes for textures")
        }
        let atlas = LightmapAtlas(packsLightmaps ? uploads : [], largestSide: Self.atlasSide)
        let pages = try atlas.pageSides.map { side throws(EngineError) in try Self.makePage(device, side: side) }
        var made: [any MTLTexture] = pages
        var placed: [(TextureHandle, any MTLTexture, TextureWindow)] = []
        var offset = 0
        var copies: [LevelCopy] = []
        func stage(_ image: ImageData, level: Int, into texture: any MTLTexture, at origin: SIMD2<Int>) {
            image.pixels.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress {
                    unsafe (staging.contents() + offset).copyMemory(from: base, byteCount: bytes.count)
                }
            }
            copies.append(
                LevelCopy(
                    offset: offset, level: level, width: image.width, height: image.height, origin: origin,
                    texture: texture))
            offset += image.pixels.count
        }
        for (handle, upload) in uploads {
            if let cell = atlas.cells[handle] {
                stage(upload.levels[0], level: 0, into: pages[cell.page], at: cell.origin)
                placed.append((handle, pages[cell.page], cell.window))
            } else {
                let texture = try Self.makeTexture(device, for: upload)
                made.append(texture)
                for (level, image) in upload.levels.enumerated() {
                    stage(image, level: level, into: texture, at: .zero)
                }
                placed.append((handle, texture, .identity))
            }
        }
        // Metal 4 runs a command only on resident memory: the staging buffer stays in the set while it is read.
        residency.addAllocations([staging] + made)
        residency.commit()
        try copy(copies, from: staging)
        residency.removeAllocation(staging)
        residency.commit()
        for (handle, texture, window) in placed {
            if textures.count <= handle.rawValue {
                textures += Array(repeating: nil, count: handle.rawValue + 1 - textures.count)
            }
            textures[handle.rawValue] = texture
            setWindow(window, for: handle)
        }
    }

    /// Lets every texture go, the cinematics' included, once the cache's own copies have finished, and puts every
    /// window back to the identity.
    ///
    /// Frames that draw with the textures are the renderer's: wait for them first
    /// (``MetalRenderer/waitUntilIdle()``), as ``MetalSceneRenderer`` does when a registration ends.
    public func removeAll() {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        residency.removeAllAllocations()
        residency.addAllocation(windows)
        residency.commit()
        for index in 0..<TextureRegistry.maximumCount { setWindow(.identity, for: TextureHandle(rawValue: index)) }
        textures = []
        retired = []
    }

    /// A level to copy: where it is in the staging buffer, its size and where it goes.
    private struct LevelCopy {
        /// The level's first byte in the staging buffer.
        let offset: Int

        /// The mipmap level, 0 for the largest.
        let level: Int

        /// The width in texels.
        let width: Int

        /// The height in texels.
        let height: Int

        /// Where its top-left texel goes in the texture.
        let origin: SIMD2<Int>

        /// The texture it goes into.
        let texture: any MTLTexture
    }

    /// Encodes the copies of a batch, sends them and waits for the GPU.
    ///
    /// - Parameters:
    ///   - copies: The levels.
    ///   - staging: The buffer holding the levels, resident with the textures.
    /// - Throws: `EngineError.fatal` when the GPU doesn't finish.
    private func copy(_ copies: [LevelCopy], from staging: any MTLBuffer) throws(EngineError) {
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        submissions += 1
        if let encoder = commandBuffer.makeComputeCommandEncoder() {
            for copy in copies {
                encoder.copy(
                    sourceBuffer: staging, sourceOffset: copy.offset, sourceBytesPerRow: copy.width * 4,
                    sourceBytesPerImage: copy.width * copy.height * 4,
                    sourceSize: MTLSize(width: copy.width, height: copy.height, depth: 1),
                    destinationTexture: copy.texture, destinationSlice: 0, destinationLevel: copy.level,
                    destinationOrigin: MTLOrigin(x: copy.origin.x, y: copy.origin.y, z: 0))
            }
            encoder.endEncoding()
        }
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: submissions)
        guard finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish copying textures")
        }
    }

    /// Makes the private texture for a set of levels.
    ///
    /// - Parameters:
    ///   - device: The GPU.
    ///   - upload: The levels.
    /// - Returns: An 8-bit RGBA texture with a level for each, reading alpha as 1 when the format has none.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    private static func makeTexture(_ device: any MTLDevice, for upload: TextureUpload) throws(EngineError)
        -> any MTLTexture
    {
        let base = upload.levels[0]
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: base.width, height: base.height, mipmapped: false)
        descriptor.mipmapLevelCount = upload.levels.count
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        if !upload.format.hasAlpha {
            descriptor.swizzle = MTLTextureSwizzleChannels(red: .red, green: .green, blue: .blue, alpha: .one)
        }
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(base.width)×\(base.height) texture")
        }
        return texture
    }
}
