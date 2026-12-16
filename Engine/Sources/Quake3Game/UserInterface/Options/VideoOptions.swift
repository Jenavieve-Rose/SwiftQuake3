// SPDX-License-Identifier: GPL-2.0-or-later

/// A set of graphics choices, as the graphics page's widgets hold them (`InitialVideoOptions_s`, `ui_video.c`).
///
/// The page keeps the choices it opened with, to show its accept button once one changes, and matches the
/// current choices against five presets to name them in its first line.
///
/// ```swift
/// let fast = VideoOptions.presets[2]
/// ```
struct VideoOptions: Equatable {
    /// The video mode (`mode`).
    var mode: Int32 = 0

    /// Fullscreen, 1, or a window, 0 (`fullscreen`).
    var fullscreen: Int32 = 0

    /// The texture detail, 0 to 3 (`tq`).
    var textureDetail: Int32 = 0

    /// Lightmaps, 0, or vertex lighting, 1 (`lighting`).
    var lighting: Int32 = 0

    /// The colour depth: default, 16 or 32 bits (`colordepth`).
    var colourDepth: Int32 = 0

    /// The texture bits: default, 16 or 32 (`texturebits`).
    var textureBits: Int32 = 0

    /// The geometric detail: low, medium or high (`geometry`).
    var geometry: Int32 = 0

    /// Bilinear, 0, or trilinear, 1, filtering (`filter`).
    var filter: Int32 = 0

    /// The default driver, 0, or Voodoo, 1 (`driver`).
    var driver: Int32 = 0

    /// Whether OpenGL extensions are allowed, 0 or 1 (`extensions`).
    var extensions: Int32 = 0

    /// The five presets: high quality, normal, fast, fastest and custom (`s_ivo_templates`).
    static let presets = [
        VideoOptions(
            mode: 4, fullscreen: 1, textureDetail: 2, lighting: 0, colourDepth: 2, textureBits: 2, geometry: 1,
            filter: 1, driver: 0, extensions: 1),
        VideoOptions(
            mode: 3, fullscreen: 1, textureDetail: 2, lighting: 0, colourDepth: 0, textureBits: 0, geometry: 1,
            filter: 0, driver: 0, extensions: 1),
        VideoOptions(
            mode: 2, fullscreen: 1, textureDetail: 1, lighting: 0, colourDepth: 1, textureBits: 0, geometry: 0,
            filter: 0, driver: 0, extensions: 1),
        VideoOptions(
            mode: 2, fullscreen: 1, textureDetail: 1, lighting: 1, colourDepth: 1, textureBits: 0, geometry: 0,
            filter: 0, driver: 0, extensions: 1),
        VideoOptions(
            mode: 3, fullscreen: 1, textureDetail: 1, lighting: 0, colourDepth: 0, textureBits: 0, geometry: 1,
            filter: 0, driver: 0, extensions: 1),
    ]
}

/// The graphics page's widgets, as their places in its menu (`graphicsoptions_t`, `ui_video.c`).
enum GraphicsSlot: Int {
    /// The preset (`list`).
    case preset = 7

    /// The driver (`driver`).
    case driver

    /// OpenGL extensions (`allow_extensions`).
    case extensions

    /// The video mode (`mode`).
    case mode

    /// The colour depth (`colordepth`).
    case colourDepth

    /// Fullscreen (`fs`).
    case fullscreen

    /// Lightmaps or vertex lighting (`lighting`).
    case lighting

    /// The geometric detail (`geometry`).
    case geometry

    /// The texture detail slider (`tq`).
    case textureDetail

    /// The texture bits (`texturebits`).
    case textureBits

    /// The texture filter (`filter`).
    case filter

    /// The driver information button (`driverinfo`).
    case driverInformation

    /// The back button (`back`).
    case back

    /// The accept button (`apply`).
    case apply
}

/// The graphics page's `id`s (`ID_BACK2` to `ID_NETWORK`, `ui_video.c`); its tabs are 106 to 109.
enum GraphicsItem: Int32 {
    /// Back (`ID_BACK2`).
    case back = 101

    /// Fullscreen, which nothing uses (`ID_FULLSCREEN`).
    case fullscreen = 102

    /// The preset (`ID_LIST`).
    case preset = 103

    /// The video mode (`ID_MODE`).
    case mode = 104

    /// The driver information (`ID_DRIVERINFO`).
    case driverInformation = 105
}
