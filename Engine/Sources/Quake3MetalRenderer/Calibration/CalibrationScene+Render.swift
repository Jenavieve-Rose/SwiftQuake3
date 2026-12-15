// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import simd

extension CalibrationScene {
    /// Draws `objects` in order and returns what they cover.
    ///
    /// Each object is drawn with ``Calibration/frontFacing``, the cull mode ``Calibration/cullMode(for:isMirror:)``
    /// gives for its culling, and `viewport` with its own depth range. The targets start cleared: colour to
    /// transparent black, identifiers to 0 and depth to ``Calibration/clearDepth``.
    ///
    /// ```swift
    /// let picture = try scene.render(
    ///     objects, clipFromObject: Calibration.screenMatrix(width: 64, height: 64),
    ///     viewport: Calibration.viewport(x: 0, y: 0, width: 64, height: 64))
    /// ```
    ///
    /// - Parameters:
    ///   - objects: The objects, drawn first to last.
    ///   - clipFromObject: The matrix from the objects' space to clip space.
    ///   - viewport: Where the view is on the targets; each object replaces its depth range.
    /// - Returns: The colour and the object number of every pixel.
    /// - Throws: `EngineError.fatal` when the objects have more than ``vertexCapacity`` corners, an encoder
    ///   can't be made or the GPU doesn't finish.
    func render(
        _ objects: [CalibrationObject], clipFromObject: simd_float4x4, viewport: MTLViewport
    ) throws(EngineError) -> CalibrationPicture {
        let corners = objects.flatMap(\.corners)
        guard corners.count <= Self.vertexCapacity else {
            throw EngineError.fatal("The calibration scene holds at most \(Self.vertexCapacity) corners")
        }
        corners.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                unsafe vertices.contents().copyMemory(from: base, byteCount: bytes.count)
            }
        }
        unsafe uniforms.contents().storeBytes(
            of: CalibrationUniforms(clipFromObject: clipFromObject), as: CalibrationUniforms.self)
        try record { commandBuffer throws(EngineError) in
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor()) else {
                throw EngineError.fatal("Couldn't begin the calibration pass")
            }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depthState)
            encoder.setArgumentTable(arguments, stages: [.vertex, .fragment])
            encoder.setFrontFacing(Calibration.frontFacing)
            var start = 0
            for object in objects {
                var objectViewport = viewport
                (objectViewport.znear, objectViewport.zfar) = object.depthRange.bounds
                encoder.setViewport(objectViewport)
                encoder.setCullMode(Calibration.cullMode(for: object.culling, isMirror: false))
                encoder.drawPrimitives(primitiveType: .triangle, vertexStart: start, vertexCount: object.corners.count)
                start += object.corners.count
            }
            encoder.endEncoding()
        }
        return CalibrationPicture(
            width: size.width, height: size.height, colours: read(colours, as: UInt8.self, count: 4),
            objectIDs: read(identifiers, as: UInt32.self, count: 1))
    }

    /// Returns the layout of the shader's calibration structures, as `calibrationLayout` reports it.
    ///
    /// - Returns: The vertex's size, alignment and offsets of its position, texture coordinate, object number
    ///   and padding; then the uniforms' size, alignment and offset of its matrix; all in bytes.
    /// - Throws: `EngineError.fatal` when the encoder can't be made or the GPU doesn't finish.
    func shaderLayout() throws(EngineError) -> [Int] {
        let table = arguments
        try record { commandBuffer throws(EngineError) in
            guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
                throw EngineError.fatal("Couldn't begin the calibration layout report")
            }
            table.setAddress(layoutReport.gpuAddress, index: 0)
            encoder.setComputePipelineState(layoutPipeline)
            encoder.setArgumentTable(table)
            encoder.dispatchThreads(
                threadsPerGrid: MTLSize(width: 1, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
            encoder.endEncoding()
        }
        // The table's buffer 0 is the vertex buffer again for the next render.
        table.setAddress(vertices.gpuAddress, index: 0)
        let values = unsafe UnsafeBufferPointer(
            start: layoutReport.contents().assumingMemoryBound(to: UInt32.self), count: 9)
        return unsafe values.map { Int($0) }
    }

    /// Records commands into the scene's command buffer, commits it and waits for the GPU to finish.
    ///
    /// - Parameter encode: Called once with the begun command buffer, to record the commands.
    /// - Throws: The error `encode` throws, or `EngineError.fatal` when the GPU doesn't finish in time.
    private func record(
        _ encode: (any MTL4CommandBuffer) throws(EngineError) -> Void
    ) throws(EngineError) {
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        submissions += 1
        do {
            try encode(commandBuffer)
        } catch {
            commandBuffer.endCommandBuffer()
            renderer.queue.signalEvent(finished, value: submissions)
            throw error
        }
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: submissions)
        guard finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the calibration scene")
        }
    }

    /// Returns the render pass over the colour, identifier and depth targets, each cleared.
    ///
    /// - Returns: The pass description.
    private func passDescriptor() -> MTL4RenderPassDescriptor {
        let pass = MTL4RenderPassDescriptor()
        for (index, texture) in [colours, identifiers].enumerated() {
            pass.colorAttachments[index].texture = texture
            pass.colorAttachments[index].loadAction = .clear
            pass.colorAttachments[index].storeAction = .store
            pass.colorAttachments[index].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = Calibration.clearDepth
        return pass
    }

    /// Returns a shared target's texels, rows from the top.
    ///
    /// - Parameters:
    ///   - texture: The target, the scene's size.
    ///   - type: The type of one channel.
    ///   - count: The number of channels per texel.
    /// - Returns: `width * height * count` values.
    private func read<Channel: BitwiseCopyable & Numeric>(
        _ texture: any MTLTexture, as type: Channel.Type, count: Int
    ) -> [Channel] {
        var texels = [Channel](repeating: 0, count: size.width * size.height * count)
        let bytesPerRow = size.width * count * MemoryLayout<Channel>.size
        texels.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                unsafe texture.getBytes(
                    base, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, size.width, size.height),
                    mipmapLevel: 0)
            }
        }
        return texels
    }
}
