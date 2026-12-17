// SPDX-License-Identifier: GPL-2.0-or-later

/// A set of choices on the port's graphics page, as its widgets hold them (D-24).
///
/// The page shown when `ui_extendedOptions` is 1 replaces id's ``VideoOptions``: it has no driver, mode or colour
/// depth, and adds the port's anisotropic filtering, anti-aliasing, fog and shadows. As on id's page, the page
/// keeps the choices it opened with, to show its accept button once one changes, and matches the current choices
/// against ``presets`` to name them in its first line. Fullscreen is not part of a preset.
///
/// ```swift
/// var choices = GraphicsChoices.presets[0]
/// choices.fullscreen = 1
/// ```
struct GraphicsChoices: Equatable {
    /// Fullscreen, 1, or a window, 0 (`r_fullscreen`).
    var fullscreen: Int32 = 1

    /// The texture detail, 0 to 3: `r_picmip` is 3 less this.
    var textureDetail: Int32 = 3

    /// Lightmaps, 0, or vertex lighting, 1 (`r_vertexLight`).
    var lighting: Int32 = 0

    /// The geometric detail: 0 low, 1 medium, 2 high (`r_lodBias` and `r_subdivisions`, as id's page sets them).
    var geometry: Int32 = 2

    /// Bilinear, 0, or trilinear, 1, filtering (`r_textureMode`).
    var filter: Int32 = 1

    /// The anisotropic filtering, an index into ``GraphicsChoices/anisotropyLevels``: 0 off, then 2×, 4×, 8×, 16×.
    var anisotropy: Int32 = 4

    /// The anti-aliasing, an index into ``GraphicsChoices/sampleCounts``: 0 off, then 2× and 4×.
    var antialiasing: Int32 = 2

    /// The fog: 0 id's (classic), 1 id's model per pixel, 2 volumetric (`r_fog`).
    var fog: Int32 = 2

    /// The dynamic lights that cast shadows into volumetric fog, 0 to 8 (`r_fogShadowLights`).
    var fogLights: Int32 = 4

    /// The haze, an index into ``GraphicsChoices/hazeDistances``: 0 off, 1 light, 2 heavy.
    var haze: Int32 = 0

    /// The model shadows, 0 to 5 (`cg_shadows`): off, id's blob, id's stencil, id's planar, shadow maps, and the
    /// repaired stencil volumes.
    var shadows: Int32 = 4

    /// The labels of the anisotropic filtering spin control.
    static let anisotropyNames = ["Off", "2x", "4x", "8x", "16x"]

    /// The `r_ext_max_anisotropy` of each anisotropic choice after off.
    static let anisotropyLevels: [Float] = [2, 4, 8, 16]

    /// The labels of the anti-aliasing spin control.
    static let antialiasingNames = ["Off", "2x MSAA", "4x MSAA"]

    /// The `r_ext_multisample` of each anti-aliasing choice.
    static let sampleCounts: [Float] = [0, 2, 4]

    /// The labels of the fog spin control, in `r_fog` order.
    static let fogNames = ["Classic", "Per Pixel", "Volumetric"]

    /// The labels of the haze spin control.
    static let hazeNames = ["Off", "Light", "Heavy"]

    /// The `r_fogHaze` of each haze choice: the distance in world units at which the haze is opaque, 0 for none.
    static let hazeDistances: [Float] = [0, 8192, 2048]

    /// The labels of the shadows spin control, in `cg_shadows` order.
    static let shadowNames = ["Off", "Blob", "Stencil", "Planar", "Shadow Maps", "Closed Volumes"]

    /// The labels of the Max FPS spin control.
    static let frameRateNames = ["Uncapped", "60", "85", "120", "144", "240"]

    /// The `com_maxfps` of each Max FPS choice; 0 runs uncapped.
    ///
    /// id's clock counts whole milliseconds, so a cap runs at 1000 divided by a whole number of milliseconds:
    /// 120 gives frames of 8 ms, 125 a second.
    static let frameRates: [Float] = [0, 60, 85, 120, 144, 240]

    /// The four presets: high quality, normal, fast and fastest; a fifth line, custom, names any other choices.
    ///
    /// High quality is what the app's host starts with (D-20 to D-23).
    static let presets = [
        GraphicsChoices(),
        GraphicsChoices(
            textureDetail: 2, geometry: 1, anisotropy: 3, antialiasing: 1, fog: 1, shadows: 5),
        GraphicsChoices(
            textureDetail: 1, geometry: 1, filter: 0, anisotropy: 0, antialiasing: 0, fog: 0, shadows: 1),
        GraphicsChoices(
            textureDetail: 1, lighting: 1, geometry: 0, filter: 0, anisotropy: 0, antialiasing: 0, fog: 0,
            shadows: 0),
    ]

    /// The labels of the preset spin control.
    static let presetNames = ["High Quality", "Normal", "Fast", "Fastest", "Custom"]

    /// Returns `true` if `self` makes the same picture as `preset`; otherwise, `false`.
    ///
    /// Fullscreen is not compared, and the fog lights and haze only matter under volumetric fog.
    ///
    /// - Parameter preset: The preset.
    /// - Returns: Whether the two match.
    func matches(_ preset: GraphicsChoices) -> Bool {
        var mine = self
        var theirs = preset
        mine.fullscreen = 0
        theirs.fullscreen = 0
        if mine.fog != 2 {
            mine.fogLights = theirs.fogLights
            mine.haze = theirs.haze
        }
        return mine == theirs
    }

    /// Returns `self` with the picture choices of `preset`, keeping fullscreen and, unless the preset is volumetric,
    /// the fog lights and haze.
    ///
    /// - Parameter preset: The preset.
    /// - Returns: The new choices.
    func applying(_ preset: GraphicsChoices) -> GraphicsChoices {
        var result = preset
        result.fullscreen = fullscreen
        if preset.fog != 2 {
            result.fogLights = fogLights
            result.haze = haze
        }
        return result
    }
}

/// The port's graphics page's widgets, as their places in its menu (D-24).
///
/// The banner, the two frames and the four tabs take places 0 to 6.
enum ExtendedGraphicsSlot: Int, CaseIterable {
    /// The preset.
    case preset = 7

    /// Fullscreen.
    case fullscreen

    /// V-Sync (`r_swapInterval`), set as soon as it changes.
    case verticalSync

    /// Max FPS (`com_maxfps`), set as soon as it changes.
    case maximumFrameRate

    /// Lightmaps or vertex lighting.
    case lighting

    /// The geometric detail.
    case geometry

    /// The texture detail slider.
    case textureDetail

    /// The texture filter.
    case filter

    /// The anisotropic filtering.
    case anisotropy

    /// The anti-aliasing.
    case antialiasing

    /// The fog.
    case fog

    /// The fog lights, greyed unless the fog is volumetric.
    case fogLights

    /// The haze, greyed unless the fog is volumetric.
    case haze

    /// The model shadows.
    case shadows

    /// The back button.
    case back

    /// The accept button, shown once a choice differs from the opening ones.
    case apply
}
