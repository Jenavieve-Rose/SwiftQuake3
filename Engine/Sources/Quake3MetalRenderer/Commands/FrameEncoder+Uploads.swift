// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

extension FrameEncoder {
    /// Records the copies of films' frames from the slot's staging buffer into their textures
    /// (`qglTexSubImage2D` in `RE_StretchRaw` and `RE_UploadCinematic`, `tr_backend.c`).
    ///
    /// The copies wait for every earlier pass on the queue that samples textures, since one may read the frame
    /// before; the next render pass waits for the copies.
    ///
    /// - Parameters:
    ///   - uploads: The frames, each with its first byte in `staging`.
    ///   - staging: The slot's ``FrameBuffers/cinematics``, filled.
    ///   - commandBuffer: The frame's command buffer.
    ///   - textures: The textures, already the frames' sizes (``TextureCache/prepareScratch(_:width:height:frame:)``).
    /// - Throws: `EngineError.fatal` when a texture is missing or the encoder can't be made.
    func encodeUploads(
        _ uploads: [(CinematicUpload, Int)], from staging: any MTLBuffer, into commandBuffer: any MTL4CommandBuffer,
        textures: TextureCache
    ) throws(EngineError) {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw EngineError.fatal("Couldn't begin copying films' frames")
        }
        encoder.label = "Cinematics"
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .blit)
        for (upload, offset) in uploads {
            let picture = upload.frame
            guard let texture = textures[upload.texture], texture.width == picture.columns,
                texture.height == picture.rows
            else {
                encoder.endEncoding()
                throw EngineError.fatal("Film \(picture.client)'s texture isn't \(picture.columns)×\(picture.rows)")
            }
            encoder.copy(
                sourceBuffer: staging, sourceOffset: offset, sourceBytesPerRow: picture.columns * 4,
                sourceBytesPerImage: picture.pixels.count,
                sourceSize: MTLSize(width: picture.columns, height: picture.rows, depth: 1),
                destinationTexture: texture,
                destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        encoder.endEncoding()
    }

    /// Records the copy of the whole frame into the read-back buffer for a screenshot (`qglReadPixels` in
    /// `RB_TakeScreenshot`, `tr_init.c`), after every pass drawn so far.
    ///
    /// - Parameter commandBuffer: The frame's command buffer.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    func encodeReadback(into commandBuffer: any MTL4CommandBuffer) throws(EngineError) {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw EngineError.fatal("Couldn't begin reading the frame back")
        }
        encoder.label = "Screenshot"
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .blit)
        let targets = renderer.targets
        encoder.copy(
            sourceTexture: targets.frame, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: targets.size.width, height: targets.size.height, depth: 1),
            destinationBuffer: targets.readback, destinationOffset: 0, destinationBytesPerRow: targets.size.width * 4,
            destinationBytesPerImage: 0)
        encoder.endEncoding()
    }
}
