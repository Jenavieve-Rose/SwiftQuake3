// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

extension TextureCache {
    /// Makes a cinematic's texture the size of its frames, when it isn't already (`RE_StretchRaw` and
    /// `RE_UploadCinematic`, `tr_backend.c`).
    ///
    /// id gave the `*scratch` image a new size with `qglTexImage2D` whenever a film's frames differed from it; the
    /// port makes a new texture then, which happens once when a film starts, and keeps the old one until the GPU
    /// has finished every frame that may sample it. Like id's `GL_RGB8`, the texture reads alpha as 1.
    ///
    /// ```swift
    /// try cache.prepareScratch(handle, width: 256, height: 256, frame: renderer.frameNumber)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The `*scratch` texture.
    ///   - width: The frames' width in texels.
    ///   - height: The frames' height in texels.
    ///   - frame: The number of the last frame committed, which may still sample the old texture.
    /// - Throws: `EngineError.fatal` when Metal can't make the texture.
    public func prepareScratch(_ handle: TextureHandle, width: Int, height: Int, frame: UInt64) throws(EngineError) {
        let completed = renderer.frameEvent.signaledValue
        let finished = retired.filter { $0.frame <= completed }
        if !finished.isEmpty {
            residency.removeAllocations(finished.map(\.texture))
            retired.removeAll { $0.frame <= completed }
        }
        if let current = self[handle], current.width == width, current.height == height {
            residency.commit()
            return
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        descriptor.swizzle = MTLTextureSwizzleChannels(red: .red, green: .green, blue: .blue, alpha: .one)
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make a \(width)×\(height) cinematic texture")
        }
        texture.label = "Cinematic"
        if let current = self[handle] { retired.append((current, frame)) }
        if textures.count <= handle.rawValue {
            textures += Array(repeating: nil, count: handle.rawValue + 1 - textures.count)
        }
        textures[handle.rawValue] = texture
        residency.addAllocation(texture)
        residency.commit()
    }
}
