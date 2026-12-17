// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

extension ShadowMaps {
    /// Makes a map: a private square depth texture, or an array of them, that passes draw into and shaders read.
    ///
    /// - Parameters:
    ///   - device: The GPU.
    ///   - size: Its texels a side.
    ///   - layers: Its layers; more than 1 makes an array.
    ///   - label: Its name in captures.
    /// - Returns: The texture.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    static func makeMap(_ device: any MTLDevice, size: Int, layers: Int = 1, label: String) throws(EngineError)
        -> any MTLTexture
    {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: depthFormat, width: size, height: size, mipmapped: false)
        if layers > 1 {
            descriptor.textureType = .type2DArray
            descriptor.arrayLength = layers
        }
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make the texture \(label)")
        }
        texture.label = label
        return texture
    }

    /// Makes a depth-only pipeline: a vertex function of the library and no fragment stage.
    ///
    /// - Parameters:
    ///   - renderer: The renderer whose library and compiler make it.
    ///   - vertex: The vertex function's name.
    ///   - isLayered: Whether the function picks a layer of an array to draw in, which needs the primitives' kind.
    /// - Returns: The pipeline.
    /// - Throws: `EngineError.fatal` when the compiler fails.
    static func makePipeline(_ renderer: MetalRenderer, vertex: String, isLayered: Bool = false) throws(EngineError)
        -> any MTLRenderPipelineState
    {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = vertex
        function.library = renderer.library
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = vertex
        descriptor.vertexFunctionDescriptor = function
        if isLayered { descriptor.inputPrimitiveTopology = .triangle }
        do {
            return try renderer.compiler.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't make the pipeline \(vertex): \(error)")
        }
    }

    /// Makes a shared buffer holding a copy of some values.
    ///
    /// - Parameters:
    ///   - device: The GPU.
    ///   - values: The values, not empty.
    /// - Returns: The buffer, or `nil` when Metal can't make it.
    static func makeBuffer<Value: BitwiseCopyable>(_ device: any MTLDevice, _ values: [Value]) -> (any MTLBuffer)? {
        values.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return nil }
            return unsafe device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
        }
    }
}
