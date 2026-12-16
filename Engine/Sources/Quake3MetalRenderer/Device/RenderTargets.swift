// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// The textures a frame is drawn into before the screen pass copies it to the surface.
///
/// ``MetalRenderer`` makes them at setup and again on a resize, never during a frame. They live only on the
/// GPU (private storage) and are always the size of the surface.
///
/// ```swift
/// let targets = try RenderTargets(device: device, size: surface.size)
/// residency.addAllocation(targets.frame)
/// ```
struct RenderTargets {
    /// The pixel format of the frame texture: 8-bit red, green, blue and alpha, as 1.32b's frame buffer.
    static let framePixelFormat = MTLPixelFormat.rgba8Unorm

    /// The pixel format of the depth texture: 32-bit float depth and an 8-bit stencil, which volume shadows
    /// count in (owner's call, doc D-18).
    static let depthPixelFormat = MTLPixelFormat.depth32Float_stencil8

    /// The texture the scene and 2D passes draw into, which the screen pass reads.
    let frame: any MTLTexture

    /// The depth the scene and 2D passes test against, 32-bit float, and the stencil, cleared each frame.
    let depth: any MTLTexture

    /// The frame's pixels read back for a screenshot: red, green, blue and alpha, rows top first.
    let readback: any MTLBuffer

    /// The size of every target.
    let size: PixelSize

    /// Makes the targets for a surface of the given size.
    ///
    /// - Parameters:
    ///   - device: The renderer's device.
    ///   - size: The surface's size.
    /// - Throws: `EngineError.fatal` when a texture or the read-back buffer can't be made.
    init(device: any MTLDevice, size: PixelSize) throws(EngineError) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.framePixelFormat, width: size.width, height: size.height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget, .shaderRead]
        guard let frame = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(size.width) × \(size.height) frame texture")
        }
        frame.label = "Frame"
        self.frame = frame
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.depthPixelFormat, width: size.width, height: size.height, mipmapped: false)
        depthDescriptor.storageMode = .private
        depthDescriptor.usage = .renderTarget
        guard let depth = device.makeTexture(descriptor: depthDescriptor) else {
            throw EngineError.fatal("Couldn't make a \(size.width) × \(size.height) depth texture")
        }
        depth.label = "Depth"
        self.depth = depth
        guard let readback = device.makeBuffer(length: size.width * size.height * 4, options: .storageModeShared) else {
            throw EngineError.fatal("Couldn't make a buffer to read back a \(size.width) × \(size.height) frame")
        }
        readback.label = "Screenshot"
        self.readback = readback
        self.size = size
    }

    /// Every allocation the targets hold, for the renderer's residency set.
    var allocations: [any MTLAllocation] {
        [frame, depth, readback]
    }
}
