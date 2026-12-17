// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation

/// Every sampler a texture can need, made once when the renderer starts.
///
/// id set filters and wrapping on each OpenGL texture (`Upload32`, `GL_TextureMode`, `R_CreateImage`). Metal keeps
/// them in sampler states instead, so there is one for each mode of filtering and each kind of edge, and
/// ``sampler(for:mode:)`` picks a texture's. Changing `r_textureMode` picks other samplers and changes no texture.
///
/// Mipmapped textures may also be filtered anisotropically (`r_ext_texture_filter_anisotropic` and
/// `r_ext_max_anisotropy`, additions to 1.32b like ioquake3's, which set it only on mipmapped images); a change of
/// the maximum makes the set again (``TextureCache/setMaximumAnisotropy(_:)``).
///
/// ```swift
/// let sampler = cache.samplers.sampler(for: registry[wall], mode: registry.textureMode)
/// arguments.setSamplerState(sampler.gpuResourceID, index: 0)
/// ```
struct TextureSamplers {
    /// What a sampler is made for.
    private struct Key {
        /// The filter of a mipmapped texture, or `nil` for the linear filter of one without mipmaps.
        let mode: TextureMode?

        /// The wrapping.
        let wrap: TextureWrap

        /// A Boolean value that indicates whether a clamped edge's border is white (`*fog`).
        let hasWhiteBorder: Bool

        /// Every key, in the order of ``index``.
        static let all: [Key] = (TextureMode.allCases.map(Optional.some) + [nil]).flatMap { mode in
            [(TextureWrap.repeat, false), (.clamp, false), (.clamp, true)].map {
                Key(mode: mode, wrap: $0.0, hasWhiteBorder: $0.1)
            }
        }

        /// The key's position in ``all``: three edges for each mode, the modes in declaration order, then no mode.
        var index: Int {
            let modeIndex = mode.flatMap { TextureMode.allCases.firstIndex(of: $0) } ?? TextureMode.allCases.count
            return modeIndex * 3 + (wrap == .repeat ? 0 : hasWhiteBorder ? 2 : 1)
        }
    }

    /// How a clamped texture is sampled past its edges.
    ///
    /// id's `GL_CLAMP` blends the edge texels with a border colour; its comment in `R_CreateFogImage` says that
    /// clamping to the edge is what it wanted, which drivers of the time often gave instead.
    static let clampAddressMode = MTLSamplerAddressMode.clampToEdge

    /// The samplers, in the order of ``Key/all``.
    private let samplers: [any MTLSamplerState]

    /// The anisotropy of mipmapped textures' samplers: 1 for none.
    let maximumAnisotropy: Int

    /// Makes every sampler.
    ///
    /// - Parameters:
    ///   - device: The GPU.
    ///   - maximumAnisotropy: The anisotropy of mipmapped textures, held between 1 (none) and 16.
    /// - Throws: `EngineError.fatal` when Metal can't make one.
    init(device: any MTLDevice, maximumAnisotropy: Int = 1) throws(EngineError) {
        let anisotropy = min(max(maximumAnisotropy, 1), 16)
        self.maximumAnisotropy = anisotropy
        var samplers: [any MTLSamplerState] = []
        for key in Key.all {
            let descriptor = Self.descriptor(
                mode: key.mode, wrap: key.wrap, hasWhiteBorder: key.hasWhiteBorder, maximumAnisotropy: anisotropy)
            guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
                throw EngineError.fatal("Couldn't make a texture sampler")
            }
            samplers.append(sampler)
        }
        self.samplers = samplers
    }

    /// Returns the sampler of a texture.
    ///
    /// - Parameters:
    ///   - entry: The texture.
    ///   - mode: The registry's mode, which only mipmapped textures follow.
    /// - Returns: The sampler.
    func sampler(for entry: TextureEntry, mode: TextureMode) -> any MTLSamplerState {
        let key = Key(
            mode: entry.isMipmapped ? mode : nil, wrap: entry.wrap,
            hasWhiteBorder: entry.wrap == .clamp && entry.hasWhiteBorder)
        return samplers[key.index]
    }

    /// Returns the descriptor of a sampler.
    ///
    /// - Parameters:
    ///   - mode: The filter of a mipmapped texture, or `nil` for one without mipmaps.
    ///   - wrap: The wrapping.
    ///   - hasWhiteBorder: `true` for a white border past clamped edges.
    ///   - maximumAnisotropy: The anisotropy of a mipmapped texture, 1 to 16; a texture without mipmaps has none.
    /// - Returns: The descriptor, usable from argument tables.
    static func descriptor(
        mode: TextureMode?, wrap: TextureWrap, hasWhiteBorder: Bool, maximumAnisotropy: Int = 1
    ) -> MTLSamplerDescriptor {
        let descriptor = MTLSamplerDescriptor()
        descriptor.supportArgumentBuffers = true
        let address = wrap == .repeat ? MTLSamplerAddressMode.repeat : clampAddressMode
        descriptor.sAddressMode = address
        descriptor.tAddressMode = address
        descriptor.borderColor = hasWhiteBorder ? .opaqueWhite : .transparentBlack
        guard let mode else {
            descriptor.minFilter = .linear
            descriptor.magFilter = .linear
            descriptor.mipFilter = .notMipmapped
            return descriptor
        }
        descriptor.magFilter = mode.magnifiesLinearly ? .linear : .nearest
        switch mode {
        case .nearest, .linear:
            descriptor.minFilter = mode == .linear ? .linear : .nearest
            descriptor.mipFilter = .notMipmapped
        case .nearestMipmapNearest, .linearMipmapNearest:
            descriptor.minFilter = mode == .linearMipmapNearest ? .linear : .nearest
            descriptor.mipFilter = .nearest
        case .nearestMipmapLinear, .linearMipmapLinear:
            descriptor.minFilter = mode == .linearMipmapLinear ? .linear : .nearest
            descriptor.mipFilter = .linear
        }
        // As ioquake3: only a texture with mip levels is filtered anisotropically.
        descriptor.maxAnisotropy = descriptor.mipFilter == .notMipmapped ? 1 : min(max(maximumAnisotropy, 1), 16)
        return descriptor
    }
}
