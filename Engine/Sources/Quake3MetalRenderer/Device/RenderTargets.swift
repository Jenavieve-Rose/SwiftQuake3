// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The textures a frame is drawn into before the screen pass copies it to the surface.
///
/// ``MetalRenderer`` makes them at setup, on a resize and when the number of samples changes, never during a
/// frame. They are always the size of the surface. The screen pass and screenshots read ``frame`` alone.
///
/// The textures a render pass draws into and throws away live only in the GPU's tile memory (`.memoryless`), as
/// Apple recommends for Apple GPUs, so they take no memory and are never written out:
///
/// - ``depth``, the depth and stencil of a frame drawn in one render pass, which is almost every frame. A frame
///   broken into several passes, where a film's frame is uploaded or a screenshot taken between them
///   (``FrameEncoder``), keeps its depth from one to the next in ``keptDepth``, in memory, instead.
/// - ``samples``, the multisampled colour (`r_ext_multisample`, an addition to 1.32b like ioquake3's). Each pass
///   resolves it into a frame texture as it ends, in tile memory. Because a frame starts from the last one's
///   picture, as id's did, each pass first draws the latest frame into its samples (``FrameSeed``); a texture
///   can't be read and resolved into in one pass, so the frame texture alternates between two
///   (``finishPass()``).
///
/// Without multisampling the passes load and store ``frame`` directly, as before.
///
/// ```swift
/// let targets = try RenderTargets(device: device, size: surface.size, sampleCount: 4)
/// residency.addAllocations(targets.allocations)
/// ```
struct RenderTargets {
    /// The pixel format of the frame texture: 8-bit red, green, blue and alpha, as 1.32b's frame buffer.
    static let framePixelFormat = MTLPixelFormat.rgba8Unorm

    /// The pixel format of the depth texture: 32-bit float depth and an 8-bit stencil, which volume shadows
    /// count in (owner's call, doc D-18).
    static let depthPixelFormat = MTLPixelFormat.depth32Float_stencil8

    /// The frame textures, one sample a pixel: one without multisampling, two with it, used in turn.
    private let frames: [any MTLTexture]

    /// The index in ``frames`` of the texture that holds the latest picture.
    private var latest = 0

    /// The multisampled colour the passes draw into and resolve, in tile memory, or `nil` without multisampling.
    let samples: (any MTLTexture)?

    /// The depth, 32-bit float, and the stencil, whose volume shadows count in it, of a frame drawn in one render
    /// pass: in tile memory, multisampled with ``samples``.
    let depth: any MTLTexture

    /// The depth and stencil of a frame broken into several render passes, kept in memory from one to the next.
    let keptDepth: any MTLTexture

    /// The frame's pixels read back for a screenshot: red, green, blue and alpha, rows top first.
    let readback: any MTLBuffer

    /// The size of every target.
    let size: PixelSize

    /// The samples a pixel has in ``samples`` and the depth textures: 1 without multisampling.
    let sampleCount: Int

    /// Makes the targets for a surface of the given size.
    ///
    /// - Parameters:
    ///   - device: The renderer's device.
    ///   - size: The surface's size.
    ///   - sampleCount: The samples a pixel has, 1 for none; the device must support it
    ///     (``MetalRenderer/supportedSampleCount(_:)``).
    /// - Throws: `EngineError.fatal` when a texture or the read-back buffer can't be made.
    init(device: any MTLDevice, size: PixelSize, sampleCount: Int = 1) throws(EngineError) {
        let isMultisampled = sampleCount > 1
        func texture(
            _ format: MTLPixelFormat, samples: Int, storage: MTLStorageMode, usage: MTLTextureUsage, label: String
        ) throws(EngineError) -> any MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: size.width, height: size.height, mipmapped: false)
            descriptor.storageMode = storage
            descriptor.usage = usage
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
            }
            guard let texture = device.makeTexture(descriptor: descriptor) else {
                throw EngineError.fatal("Couldn't make a \(size.width) × \(size.height) \(label.lowercased()) texture")
            }
            texture.label = label
            return texture
        }
        frames = try (0..<(isMultisampled ? 2 : 1)).map { index throws(EngineError) in
            try texture(
                Self.framePixelFormat, samples: 1, storage: .private, usage: [.renderTarget, .shaderRead],
                label: "Frame \(index)")
        }
        samples =
            isMultisampled
            ? try texture(
                Self.framePixelFormat, samples: sampleCount, storage: .memoryless, usage: .renderTarget,
                label: "Frame samples")
            : nil
        depth = try texture(
            Self.depthPixelFormat, samples: sampleCount, storage: .memoryless, usage: .renderTarget, label: "Depth")
        keptDepth = try texture(
            Self.depthPixelFormat, samples: sampleCount, storage: .private, usage: .renderTarget, label: "Kept depth")
        guard let readback = device.makeBuffer(length: size.width * size.height * 4, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make a buffer to read back a \(size.width) × \(size.height) frame")
        }
        readback.label = "Screenshot"
        self.readback = readback
        self.size = size
        self.sampleCount = sampleCount
    }

    /// The frame texture that holds the latest picture, one sample a pixel, which the screen pass, screenshots
    /// and the next pass's ``FrameSeed`` read.
    var frame: any MTLTexture { frames[latest] }

    /// Every allocation in memory the targets hold, for the renderer's residency set; the textures in tile
    /// memory have none.
    var allocations: [any MTLAllocation] {
        frames + [keptDepth, readback]
    }

    /// Points a pass's colour attachment at the targets: ``frame`` alone, or ``samples`` resolved into the other
    /// frame texture.
    ///
    /// Without multisampling the attachment loads and stores ``frame``. With it the samples start undefined and
    /// the pass must draw ``frame`` into them first (``FrameSeed``); the pass resolves them as it ends, and the
    /// caller then calls ``finishPass()``.
    ///
    /// - Parameter attachment: The pass's first colour attachment.
    func attachColour(to attachment: MTLRenderPassColorAttachmentDescriptor) {
        if let samples {
            attachment.texture = samples
            attachment.resolveTexture = frames[1 - latest]
            attachment.loadAction = .dontCare
            attachment.storeAction = .multisampleResolve
        } else {
            attachment.texture = frame
            attachment.loadAction = .load
            attachment.storeAction = .store
        }
    }

    /// Makes the texture a pass attached with ``attachColour(to:)`` resolves into the one that holds the latest
    /// picture.
    ///
    /// Call it once for each such pass, in the order the passes are recorded. Without multisampling it does
    /// nothing.
    mutating func finishPass() {
        if samples != nil { latest = 1 - latest }
    }
}
