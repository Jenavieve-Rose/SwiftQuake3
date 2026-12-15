// SPDX-License-Identifier: GPL-2.0-or-later

/// A texture's number, in the order textures were created (`image_t` in `tr.images`).
///
/// ``TextureRegistry`` gives them out from 0, and they stay valid until the renderer restarts.
///
/// ```swift
/// let wall = try registry.find("textures/base_wall/concrete.tga", isMipmapped: true, allowsPicmip: true,
///     wrap: .repeat)
/// registry[wall!].uploadWidth
/// ```
public struct TextureHandle: RawRepresentable, Equatable, Hashable, Sendable {
    /// The texture's position in the order of creation.
    public let rawValue: Int

    /// Creates a handle from its number.
    ///
    /// - Parameter rawValue: The number. One that was never given out finds nothing.
    public init(rawValue: Int) { self.rawValue = rawValue }
}

/// What the renderer keeps of a texture: its name, how it was made and its size on the GPU (`image_t`).
///
/// ``TextureRegistry`` makes one with each texture. The texels themselves go to ``TextureCache`` once and are not
/// kept here.
///
/// ```swift
/// let entry = registry[handle]
/// entry.uploadWidth  // 64 for a 256-texel image with r_picmip 2
/// ```
public struct TextureEntry: Equatable, Sendable {
    /// The name it was created with, as given.
    public let name: String

    /// The image's width before resampling and picmip.
    public let width: Int

    /// The image's height before resampling and picmip.
    public let height: Int

    /// The width of the largest level.
    public let uploadWidth: Int

    /// The height of the largest level.
    public let uploadHeight: Int

    /// The number of levels: 1 without mipmaps.
    public let levelCount: Int

    /// The kind of texture id asked for.
    public let format: TextureFormat

    /// A Boolean value that indicates whether the texture has mipmaps, and so follows ``TextureMode``.
    public let isMipmapped: Bool

    /// A Boolean value that indicates whether `r_picmip` halved the texture.
    public let allowsPicmip: Bool

    /// What the texture does past its edges.
    public let wrap: TextureWrap

    /// A Boolean value that indicates whether the border beyond a clamped edge is white rather than transparent
    /// black.
    ///
    /// Only the fog texture's is (`R_CreateFogImage`).
    public internal(set) var hasWhiteBorder = false
}

/// The handles of the images the renderer makes itself (`tr.defaultImage` and the others, `tr_local.h`).
///
/// ``TextureRegistry`` creates these first, so `*default` is handle 0.
///
/// ```swift
/// let missing = registry.builtIn.defaultTexture
/// ```
public struct BuiltInTextures: Sendable {
    /// The grey box shown for a missing image (`tr.defaultImage`).
    public let defaultTexture: TextureHandle

    /// Solid white, drawn instead of turning texturing off (`tr.whiteImage`).
    public let white: TextureHandle

    /// Grey at ``ColorMappings/identityLightByte``, the lightmap of surfaces without one (`tr.identityLightImage`).
    public let identityLight: TextureHandle

    /// The textures cinematics draw into, one for each film that can play at once (`tr.scratchImage`).
    public let scratch: [TextureHandle]

    /// The falloff blob of dynamic lights (`tr.dlightImage`).
    public let dynamicLight: TextureHandle

    /// The fog density by distance and depth (`tr.fogImage`).
    public let fog: TextureHandle
}
