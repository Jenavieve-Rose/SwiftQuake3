// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
public import Quake3Foundation

/// A surface that keeps each finished frame in a texture the CPU can read, instead of showing it.
///
/// Tests and `q3tool` draw into one to check what the renderer drew without a window. The surface owns one
/// texture, made when the surface is made and again on ``resize(to:)``; every frame is drawn into it, so
/// after ``MetalRenderer/waitUntilIdle()`` it holds the last frame.
///
/// ```swift
/// let surface = try OffscreenSurface(device: device, size: PixelSize(width: 4, height: 4))
/// let renderer = try MetalRenderer(device: device, surface: surface)
/// try renderer.drawFrame(clearingTo: SIMD4(1, 0, 0, 1))
/// try renderer.waitUntilIdle()
/// let pixels = surface.readPixels()
/// ```
public final class OffscreenSurface: PresentationSurface {
    /// The pixel format of the surface's texture: 8-bit blue, green, red and alpha, the same as a window's.
    public let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// The size of the surface's texture.
    public private(set) var size: PixelSize

    /// The residency set that holds the surface's texture.
    public let residencySet: any MTLResidencySet

    /// The device the surface's texture is made on.
    private let device: any MTLDevice

    /// The texture every frame is drawn into.
    private var texture: any MTLTexture

    /// Creates a surface of the given size.
    ///
    /// - Parameters:
    ///   - device: The device the renderer that draws into the surface runs on.
    ///   - size: The size of the surface's texture.
    /// - Throws: `EngineError.fatal` when the texture or the residency set can't be made.
    public init(device: any MTLDevice, size: PixelSize) throws(EngineError) {
        self.device = device
        self.size = size
        let descriptor = MTLResidencySetDescriptor()
        descriptor.label = "Offscreen surface"
        do {
            residencySet = try device.makeResidencySet(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't make the offscreen surface's residency set: \(error)")
        }
        texture = try Self.makeTexture(device: device, size: size, pixelFormat: pixelFormat)
        residencySet.addAllocation(texture)
        residencySet.commit()
    }

    /// Replaces the surface's texture with one of the given size.
    ///
    /// Call it only when the GPU no longer uses the old texture; ``MetalRenderer/resize(to:)`` waits for
    /// that first.
    ///
    /// - Parameter size: The new size.
    /// - Throws: `EngineError.fatal` when the texture can't be made.
    public func resize(to size: PixelSize) throws(EngineError) {
        let replacement = try Self.makeTexture(device: device, size: size, pixelFormat: pixelFormat)
        residencySet.removeAllocation(texture)
        residencySet.addAllocation(replacement)
        residencySet.commit()
        texture = replacement
        self.size = size
    }

    /// Returns the surface's texture, with no drawable.
    ///
    /// - Returns: The target; an offscreen surface always has one.
    public func nextTarget() -> PresentationTarget? {
        PresentationTarget(texture: texture, drawable: nil)
    }

    /// Returns the texture's pixels, row by row from the top, four bytes each in blue, green, red, alpha order.
    ///
    /// Call ``MetalRenderer/waitUntilIdle()`` first, so that the GPU has finished writing the texture.
    ///
    /// - Returns: `size.width * size.height * 4` bytes.
    /// - Complexity: O(*n*), where *n* is the number of pixels.
    public func readPixels() -> [UInt8] {
        let bytesPerRow = size.width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * size.height)
        let region = MTLRegionMake2D(0, 0, size.width, size.height)
        pixels.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                unsafe texture.getBytes(base, bytesPerRow: bytesPerRow, from: region, mipmapLevel: 0)
            }
        }
        return pixels
    }

    /// Makes a texture the CPU can read and the screen pass can draw into.
    ///
    /// - Parameters:
    ///   - device: The device to make it on.
    ///   - size: Its size.
    ///   - pixelFormat: Its pixel format.
    /// - Returns: A shared-storage texture with render-target and shader-read usage.
    /// - Throws: `EngineError.fatal` when the device can't make it.
    private static func makeTexture(
        device: any MTLDevice, size: PixelSize, pixelFormat: MTLPixelFormat
    ) throws(EngineError) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat, width: size.width, height: size.height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(size.width) × \(size.height) offscreen surface")
        }
        texture.label = "Offscreen surface"
        return texture
    }
}
