// SPDX-License-Identifier: GPL-2.0-or-later

/// How fog is drawn (`r_fog`, doc D-21): id's way, id's model at every pixel, or lit volumetric fog.
///
/// The renderer reads it at each registration, as it reads every latched variable, so the pipelines each mode
/// needs are compiled before a frame uses them. The renderer's default is id's fog, which every id comparison
/// pins; the app's host starts the volumetric fog.
///
/// ```swift
/// var settings = WorldSettings()
/// settings.fog = FogMode(variable: 1)  // .perPixel
/// ```
public enum FogMode: Int, Equatable, Sendable {
    /// id's fog: colours faded at each vertex and the fog pass's coordinates worked out at each vertex
    /// (`RB_CalcFogTexCoords`), `r_fog 0`.
    case vertex = 0

    /// id's fog model worked out at every pixel, so a polygon that crosses the fog's surface fogs smoothly,
    /// `r_fog 1`.
    case perPixel = 1

    /// Lit volumetric fog with light shafts, `r_fog 2`; mirrors and portals draw per-pixel fog.
    case volumetric = 2

    /// Creates the mode a value of `r_fog` asks for.
    ///
    /// - Parameter variable: The variable's integer value; values past 2 count as 2 and values under 0 as 0.
    public init(variable: Int) {
        self = FogMode(rawValue: min(max(variable, 0), 2)) ?? .vertex
    }

    /// A Boolean value that indicates whether stages in fog work out their fog at each pixel.
    public var isPerPixel: Bool { self != .vertex }
}
