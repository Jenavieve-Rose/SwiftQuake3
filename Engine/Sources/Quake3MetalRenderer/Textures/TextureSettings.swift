// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The cvars and display facts that decide how an image becomes a texture.
///
/// id's renderer reads these from cvars (`R_Register`, `tr_init.c`) and from what the display reported
/// (`glConfig`). The defaults are id's. The renderer makes a value when it starts or restarts, and
/// ``TextureRegistry`` keeps it: like id's latched cvars, a change takes effect at the next restart.
///
/// ```swift
/// var settings = TextureSettings()
/// settings.picmip = 0
/// let registry = try TextureRegistry(settings: settings, assets: assets)
/// ```
public struct TextureSettings: Equatable, Sendable {
    /// The number of times textures that allow it are halved in each direction (`r_picmip`).
    public var picmip = 1

    /// A Boolean value that indicates whether a size that isn't a power of two is rounded down rather than up
    /// (`r_roundImagesDown`).
    public var roundsImagesDown = true

    /// A Boolean value that indicates whether mipmaps average 2×2 texels rather than use id's 4×4 filter
    /// (`r_simpleMipMaps`).
    public var usesSimpleMipMaps = true

    /// A Boolean value that indicates whether each mipmap level is tinted to show which one is drawn
    /// (`r_colorMipLevels`).
    public var colorsMipLevels = false

    /// The bits per texel asked for: 16, 32, or 0 for the driver's choice (`r_texturebits`).
    ///
    /// The port stores every texture with 8 bits per channel; this decides only the ``TextureFormat`` recorded,
    /// as id asked OpenGL for it.
    public var textureBits = 0

    /// The overbright bits asked for (`r_overBrightBits`); ``ColorMappings`` decides how many are used.
    public var overBrightBits = 1

    /// The factor by which mipmapped textures are brightened (`r_intensity`); values below 1 count as 1.
    public var intensity: Float = 1

    /// The display's gamma (`r_gamma`), held between 0.5 and 3.
    public var gamma: Float = 1

    /// A Boolean value that indicates whether the game fills the screen (`r_fullscreen`).
    ///
    /// id never uses overbright bits in a window.
    public var isFullscreen = true

    /// The display's bits per pixel (`glConfig.colorBits`); 16 allows one overbright bit, more allow two.
    public var colorBits = 32

    /// The widest and tallest texture allowed (`glConfig.maxTextureSize`): larger ones are halved until they fit.
    ///
    /// The default is the limit of Apple silicon's GPUs.
    public var maximumTextureSize = 16_384

    /// A Boolean value that indicates whether gamma is applied to the whole screen rather than baked into
    /// textures (`glConfig.deviceSupportsGamma`).
    ///
    /// The port's final pass applies gamma (design doc 10.7), so the renderer always sets this. Tests clear it to
    /// check id's other path.
    public var deviceSupportsGamma = true

    /// How mipmapped textures are filtered (`r_textureMode`).
    public var textureMode = TextureMode.linearMipmapNearest

    /// Creates id's default settings.
    public init() {}
}

/// A way of filtering mipmapped textures, as `r_textureMode` names it (`modes`, `tr_image.c`).
///
/// Textures without mipmaps are always filtered linearly. `GL_TextureMode` changes the mode of every
/// mipmapped texture at once.
///
/// ```swift
/// TextureMode(named: "gl_linear_mipmap_linear")  // .linearMipmapLinear
/// ```
public enum TextureMode: String, CaseIterable, Sendable {
    /// The nearest texel of the base level.
    case nearest = "GL_NEAREST"

    /// The four nearest texels of the base level, blended.
    case linear = "GL_LINEAR"

    /// The nearest texel of the nearest level.
    case nearestMipmapNearest = "GL_NEAREST_MIPMAP_NEAREST"

    /// Four blended texels of the nearest level; id's default.
    case linearMipmapNearest = "GL_LINEAR_MIPMAP_NEAREST"

    /// The nearest texel of the two nearest levels, blended.
    case nearestMipmapLinear = "GL_NEAREST_MIPMAP_LINEAR"

    /// Four blended texels of the two nearest levels, blended: trilinear.
    case linearMipmapLinear = "GL_LINEAR_MIPMAP_LINEAR"

    /// Finds a mode by its name, in any case; returns `nil` for a name id doesn't know.
    ///
    /// - Parameter name: The name, such as `GL_LINEAR_MIPMAP_NEAREST`.
    public init?(named name: String) {
        guard let mode = Self.allCases.first(where: { $0.rawValue.lowercasedASCII == name.lowercasedASCII }) else {
            return nil
        }
        self = mode
    }

    /// A Boolean value that indicates whether the mode blends texels when a texture is drawn larger than it is.
    public var magnifiesLinearly: Bool {
        switch self {
        case .nearest, .nearestMipmapNearest, .nearestMipmapLinear: false
        case .linear, .linearMipmapNearest, .linearMipmapLinear: true
        }
    }
}

/// What a texture does past its edges (`glWrapClampMode`).
public enum TextureWrap: Sendable {
    /// The texture repeats (`GL_REPEAT`).
    case `repeat`

    /// The edge texels stretch outwards (`GL_CLAMP`).
    case clamp
}

/// The kind of texture id asked OpenGL for, which `Upload32` chooses from the texels and the cvars.
///
/// The port stores every texture as 8-bit RGBA. A format without alpha is sampled with alpha 1, as OpenGL did.
public enum TextureFormat: Sendable {
    /// Red, green and blue at the driver's depth (`3`).
    case rgb

    /// Red, green, blue and alpha at the driver's depth (`4`).
    case rgba

    /// Red, green and blue at 8 bits each (`GL_RGB8`).
    case rgb8

    /// Red, green, blue and alpha at 8 bits each (`GL_RGBA8`).
    case rgba8

    /// Red, green and blue at 5 bits each (`GL_RGB5`).
    case rgb5

    /// Red, green, blue and alpha at 4 bits each (`GL_RGBA4`).
    case rgba4

    /// A Boolean value that indicates whether the texture keeps its alpha.
    public var hasAlpha: Bool {
        switch self {
        case .rgba, .rgba8, .rgba4: true
        case .rgb, .rgb8, .rgb5: false
        }
    }
}
