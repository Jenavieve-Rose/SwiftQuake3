// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The textures a frame is drawn into before the screen pass copies it to the surface.
///
/// ``MetalRenderer`` makes them at setup, on a resize and when the number of samples changes, never during a
/// frame. They live only on the GPU (private storage) and are always the size of the surface.
///
/// Without multisampling the passes draw straight into ``frame``. With it (`r_ext_multisample`, an addition to
/// 1.32b like ioquake3's) they draw into ``samples`` and a multisampled ``depth``, and each pass resolves its
/// colour into ``frame`` as it ends; ``attachColour(to:keepsSamples:)`` sets a pass up either way. The screen pass
/// and screenshots read ``frame`` alone.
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

    /// The texture that holds the finished frame, one sample a pixel, which the screen pass and screenshots read.
    let frame: any MTLTexture

    /// The multisampled colour the passes draw into and resolve into ``frame``, or `nil` without multisampling.
    let samples: (any MTLTexture)?

    /// The depth the scene and 2D passes test against, 32-bit float, and the stencil, multisampled with
    /// ``samples``.
    let depth: any MTLTexture

    /// The frame's pixels read back for a screenshot: red, green, blue and alpha, rows top first.
    let readback: any MTLBuffer

    /// The size of every target.
    let size: PixelSize

    /// The samples a pixel has in ``samples`` and ``depth``: 1 without multisampling.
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
        func texture(_ format: MTLPixelFormat, samples: Int, usage: MTLTextureUsage, label: String) throws(EngineError)
            -> any MTLTexture
        {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: size.width, height: size.height, mipmapped: false)
            descriptor.storageMode = .private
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
        frame = try texture(Self.framePixelFormat, samples: 1, usage: [.renderTarget, .shaderRead], label: "Frame")
        samples =
            isMultisampled
            ? try texture(Self.framePixelFormat, samples: sampleCount, usage: .renderTarget, label: "Frame samples")
            : nil
        depth = try texture(Self.depthPixelFormat, samples: sampleCount, usage: .renderTarget, label: "Depth")
        guard let readback = device.makeBuffer(length: size.width * size.height * 4, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make a buffer to read back a \(size.width) × \(size.height) frame")
        }
        readback.label = "Screenshot"
        self.readback = readback
        self.size = size
        self.sampleCount = sampleCount
    }

    /// Every allocation the targets hold, for the renderer's residency set.
    var allocations: [any MTLAllocation] {
        [frame, depth, readback] + (samples.map { [$0] } ?? [])
    }

    /// Points a pass's colour attachment at the targets: ``frame`` alone, or ``samples`` resolved into ``frame``.
    ///
    /// The attachment loads what the targets hold unless the caller sets another load action after.
    ///
    /// - Parameters:
    ///   - attachment: The pass's first colour attachment.
    ///   - keepsSamples: `true` while a later pass loads the samples, so they are stored as well as resolved.
    ///     Passes always keep them, because a frame starts from the last one's picture, as id's did.
    func attachColour(to attachment: MTLRenderPassColorAttachmentDescriptor, keepsSamples: Bool = true) {
        attachment.loadAction = .load
        if let samples {
            attachment.texture = samples
            attachment.resolveTexture = frame
            attachment.storeAction = keepsSamples ? .storeAndMultisampleResolve : .multisampleResolve
        } else {
            attachment.texture = frame
            attachment.storeAction = .store
        }
    }
}
