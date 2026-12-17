// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

extension FroxelVolume {
    /// Makes one of the froxel grids, a private `rgba16Float` 3D texture that the kernels read and write.
    ///
    /// The grid is ``FroxelGrid/width`` by ``FroxelGrid/height`` by ``FroxelGrid/depth`` texels.
    ///
    /// - Parameters:
    ///   - device: The device.
    ///   - label: The texture's label.
    /// - Returns: The texture.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    static func makeGrid(_ device: any MTLDevice, label: String) throws(EngineError) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba16Float
        descriptor.width = FroxelGrid.width
        descriptor.height = FroxelGrid.height
        descriptor.depth = FroxelGrid.depth
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make the texture \(label)")
        }
        texture.label = label
        return texture
    }

    /// Makes a 1×1 depth texture to bind where a shadow map is missing; the kernel never reads it.
    ///
    /// - Parameters:
    ///   - device: The device.
    ///   - type: `.type2D` for a sun map's place, `.type2DArray` (one layer) for the lights' maps.
    ///   - label: The texture's label.
    /// - Returns: The texture.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    static func makePlaceholder(_ device: any MTLDevice, type: MTLTextureType, label: String) throws(EngineError)
        -> any MTLTexture
    {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: ShadowMaps.depthFormat, width: 1, height: 1, mipmapped: false)
        descriptor.textureType = type
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make the texture \(label)")
        }
        texture.label = label
        return texture
    }

    /// Makes the sampler that surfaces read the integrated grid with: linear between texels and slices, clamped
    /// to the grid's edges, so a pixel past the last slice reads the last.
    ///
    /// - Parameter device: The device.
    /// - Returns: The sampler, usable from argument tables.
    /// - Throws: `EngineError.fatal` when Metal can't make it.
    static func makeGridSampler(_ device: any MTLDevice) throws(EngineError) -> any MTLSamplerState {
        let descriptor = MTLSamplerDescriptor()
        descriptor.supportArgumentBuffers = true
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        descriptor.rAddressMode = .clampToEdge
        descriptor.label = "Fog volume: grid"
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw EngineError.fatal("Couldn't make the fog volume's sampler")
        }
        return sampler
    }

    /// Compiles a kernel from `Shaders/FogVolume.metal`.
    ///
    /// - Parameters:
    ///   - renderer: The renderer whose library and compiler are used.
    ///   - name: The kernel's name.
    /// - Returns: The pipeline.
    /// - Throws: `EngineError.fatal` when it doesn't compile.
    static func makeKernel(_ renderer: MetalRenderer, name: String) throws(EngineError)
        -> any MTLComputePipelineState
    {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = name
        function.library = renderer.library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.label = name
        descriptor.computeFunctionDescriptor = function
        do {
            return try renderer.compiler.makeComputePipelineState(descriptor: descriptor)
        } catch {
            throw EngineError.fatal("Couldn't compile the kernel \(name): \(error)")
        }
    }
}
