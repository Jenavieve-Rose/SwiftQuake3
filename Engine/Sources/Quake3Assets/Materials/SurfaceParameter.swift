// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The flags that a `surfaceparm` directive stands for (`infoParms`, `tr_shader.c`).
///
/// The map compiler has the same table and puts the flags into the map. ``MaterialParser`` looks them up by name.
struct SurfaceParameter: Sendable {
    /// The properties of the surface.
    let surface: SurfaceFlags

    /// The kinds of space behind it.
    let contents: ContentFlags

    /// Returns the flags of a name.
    ///
    /// - Parameter name: The name, in any case.
    /// - Returns: The flags, or `nil` for a name that isn't known.
    static func named(_ name: String) -> SurfaceParameter? {
        let key = name.lowercasedASCII
        if let contents = contentNames[key] { return SurfaceParameter(surface: [], contents: contents) }
        return surfaceNames[key].map { SurfaceParameter(surface: $0, contents: []) }
    }

    /// The names that stand for a kind of space.
    private static let contentNames: [String: ContentFlags] = [
        "water": .water, "slime": .slime, "lava": .lava, "playerclip": .playerClip, "monsterclip": .monsterClip,
        "nodrop": .noDrop, "origin": .origin, "trans": .translucent, "detail": .detail, "structural": .structural,
        "areaportal": .areaPortal, "clusterportal": .clusterPortal, "donotenter": .doNotEnter, "fog": .fog,
    ]

    /// The names that stand for a property of the surface.
    private static let surfaceNames: [String: SurfaceFlags] = [
        "nonsolid": .nonSolid, "sky": .sky, "lightfilter": .lightFilter, "alphashadow": .alphaShadow, "hint": .hint,
        "slick": .slick, "noimpact": .noImpact, "nomarks": .noMarks, "ladder": .ladder, "nodamage": .noDamage,
        "metalsteps": .metalSteps, "flesh": .flesh, "nosteps": .noSteps, "nodraw": .noDraw,
        "pointlight": .pointLight, "nolightmap": .noLightmap, "nodlight": .noDynamicLight, "dust": .dust,
    ]
}
