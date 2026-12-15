// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

extension TextureCache {
    /// Returns the address of a texture's window, which the material fragment stage reads.
    ///
    /// - Parameter handle: The texture; one past the table reads handle 0's, the default texture's identity.
    /// - Returns: The address in ``windows``.
    public func windowAddress(for handle: TextureHandle) -> MTLGPUAddress {
        let index = (0..<TextureRegistry.maximumCount).contains(handle.rawValue) ? handle.rawValue : 0
        return windows.gpuAddress + UInt64(index * MemoryLayout<TextureWindow>.stride)
    }

    /// Writes a texture's window into the table.
    ///
    /// A handle is written once while frames may read the table: the registry never reuses one before
    /// ``removeAll()``, which runs after the renderer is idle.
    ///
    /// - Parameters:
    ///   - window: The window.
    ///   - handle: The texture, below ``TextureRegistry/maximumCount``.
    func setWindow(_ window: TextureWindow, for handle: TextureHandle) {
        guard (0..<TextureRegistry.maximumCount).contains(handle.rawValue) else { return }
        unsafe windows.contents().storeBytes(
            of: window, toByteOffset: handle.rawValue * MemoryLayout<TextureWindow>.stride, as: TextureWindow.self)
    }

    /// Makes an empty atlas page for lightmaps, which have no alpha.
    ///
    /// - Parameters:
    ///   - device: The GPU.
    ///   - side: The page's width and height.
    /// - Returns: An 8-bit RGBA texture of one level, reading alpha as 1.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    static func makePage(_ device: any MTLDevice, side: Int) throws(EngineError) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        descriptor.swizzle = MTLTextureSwizzleChannels(red: .red, green: .green, blue: .blue, alpha: .one)
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(side)×\(side) lightmap atlas page")
        }
        texture.label = "Lightmap atlas"
        return texture
    }
}
