// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// The levels of a texture, made from an image as id made them for OpenGL (`Upload32`, `tr_image.c`).
///
/// The image is resampled to powers of two, halved for `r_picmip`, halved again until it fits the largest
/// texture, brightened, and, when it is mipmapped, reduced level by level to 1×1. Each step is in
/// ``TexelFilters``. ``TextureRegistry`` makes one for each texture it creates, and ``TextureCache`` copies its
/// levels to the GPU.
///
/// ```swift
/// let upload = try TextureUpload(
///     image: image, isMipmapped: true, allowsPicmip: true, isLightmap: false,
///     settings: settings, mappings: ColorMappings(settings: settings))
/// upload.levels.count  // 4 for an 8×8 image
/// ```
public struct TextureUpload: Sendable {
    /// The levels, largest first; one when the texture isn't mipmapped.
    public let levels: [ImageData]

    /// The kind of texture id asked for.
    public let format: TextureFormat

    /// A Boolean value that indicates whether the texture is a map's lightmap, which the cache packs into an
    /// atlas (``LightmapAtlas``).
    public let isLightmap: Bool

    /// Makes a texture's levels.
    ///
    /// One quirk is kept: a texture without mipmaps whose size needs no change is uploaded as it is, without the
    /// gamma that ``TexelFilters/lightScale(_:count:onlyGamma:mappings:deviceSupportsGamma:)`` would bake in.
    ///
    /// - Parameters:
    ///   - image: The image.
    ///   - isMipmapped: `true` to make every level down to 1×1.
    ///   - allowsPicmip: `true` to halve the texture `r_picmip` times.
    ///   - isLightmap: `true` for a lightmap, which keeps no alpha.
    ///   - settings: The cvars and display facts.
    ///   - mappings: The brightness tables made from `settings`.
    /// - Throws: `EngineError.drop` when the resampled image would be wider than 2,048 texels.
    public init(
        image: ImageData, isMipmapped: Bool, allowsPicmip: Bool, isLightmap: Bool, settings: TextureSettings,
        mappings: ColorMappings
    ) throws(EngineError) {
        self.isLightmap = isLightmap
        var texels = image.pixels
        var width = image.width
        var height = image.height
        var scaledWidth = Self.powerOfTwo(atLeast: width)
        var scaledHeight = Self.powerOfTwo(atLeast: height)
        if settings.roundsImagesDown && scaledWidth > width { scaledWidth >>= 1 }
        if settings.roundsImagesDown && scaledHeight > height { scaledHeight >>= 1 }
        if scaledWidth != width || scaledHeight != height {
            texels = try TexelFilters.resample(
                texels, width: width, height: height, toWidth: scaledWidth, toHeight: scaledHeight)
            width = scaledWidth
            height = scaledHeight
        }
        if allowsPicmip {
            scaledWidth >>= settings.picmip
            scaledHeight >>= settings.picmip
        }
        scaledWidth = max(scaledWidth, 1)
        scaledHeight = max(scaledHeight, 1)
        while scaledWidth > settings.maximumTextureSize || scaledHeight > settings.maximumTextureSize {
            scaledWidth >>= 1
            scaledHeight >>= 1
        }
        format = Self.format(of: texels.prefix(width * height * 4), isLightmap: isLightmap, settings: settings)
        if scaledWidth == width && scaledHeight == height && !isMipmapped {
            levels = [ImageData(width: width, height: height, pixels: Array(texels.prefix(width * height * 4)))]
            return
        }
        while width > scaledWidth || height > scaledHeight {
            TexelFilters.mipMap(&texels, width: width, height: height, isSimple: settings.usesSimpleMipMaps)
            width = max(width >> 1, 1)
            height = max(height >> 1, 1)
        }
        var scaled = Array(texels.prefix(width * height * 4))
        TexelFilters.lightScale(
            &scaled, count: width * height, onlyGamma: !isMipmapped, mappings: mappings,
            deviceSupportsGamma: settings.deviceSupportsGamma)
        var made = [ImageData(width: width, height: height, pixels: scaled)]
        while isMipmapped && (width > 1 || height > 1) {
            TexelFilters.mipMap(&scaled, width: width, height: height, isSimple: settings.usesSimpleMipMaps)
            width = max(width >> 1, 1)
            height = max(height >> 1, 1)
            if settings.colorsMipLevels {
                TexelFilters.blendOver(
                    &scaled, count: width * height, blend: TexelFilters.mipBlendColors[made.count % 16])
            }
            made.append(ImageData(width: width, height: height, pixels: Array(scaled.prefix(width * height * 4))))
        }
        levels = made
    }

    /// Returns the smallest power of two that is at least a size.
    ///
    /// - Parameter size: A width or height.
    /// - Returns: The power of two; 1 for a size of 0.
    private static func powerOfTwo(atLeast size: Int) -> Int {
        var power = 1
        while power < size { power <<= 1 }
        return power
    }

    /// Returns the kind of texture id asks for.
    ///
    /// A lightmap is always `3`. Otherwise one texel whose alpha isn't 255 makes a texture with alpha, and
    /// `r_texturebits` picks the depth.
    ///
    /// - Parameters:
    ///   - texels: The texels at the resampled size, before any halving.
    ///   - isLightmap: `true` for a lightmap.
    ///   - settings: The cvars.
    /// - Returns: The format.
    private static func format(
        of texels: ArraySlice<UInt8>, isLightmap: Bool, settings: TextureSettings
    ) -> TextureFormat {
        guard !isLightmap else { return .rgb }
        let base = texels.startIndex
        let hasAlpha = stride(from: 3, to: texels.count, by: 4).contains { texels[base + $0] != 255 }
        switch (hasAlpha, settings.textureBits) {
        case (false, 16): return .rgb5
        case (false, 32): return .rgb8
        case (false, _): return .rgb
        case (true, 16): return .rgba4
        case (true, 32): return .rgba8
        case (true, _): return .rgba
        }
    }
}
