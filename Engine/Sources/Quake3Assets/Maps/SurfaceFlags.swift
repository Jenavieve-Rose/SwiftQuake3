// SPDX-License-Identifier: GPL-2.0-or-later

/// What a surface is like to walk on, shoot at and light (`SURF_*`, `surfaceflags.h`).
///
/// The map compiler took them from the material scripts and stored them with each of a map's materials.
/// Collision returns them with every hit, and a ``MaterialDefinition`` has the ones its own script sets.
///
/// ```swift
/// if trace.surfaceFlags.contains(.slick) { friction = 0 }
/// ```
public struct SurfaceFlags: OptionSet, Hashable, Sendable {
    /// id's bits, as map files store them.
    public let rawValue: UInt32

    /// Creates a set from id's bits.
    ///
    /// Bits without a name are kept.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Falling on it never hurts (`SURF_NODAMAGE`).
    public static let noDamage = SurfaceFlags(rawValue: 0x1)

    /// It has almost no friction (`SURF_SLICK`).
    public static let slick = SurfaceFlags(rawValue: 0x2)

    /// It shows the sky (`SURF_SKY`).
    public static let sky = SurfaceFlags(rawValue: 0x4)

    /// It can be climbed (`SURF_LADDER`).
    ///
    /// Nothing in the game reads it.
    public static let ladder = SurfaceFlags(rawValue: 0x8)

    /// Missiles vanish on it without exploding (`SURF_NOIMPACT`).
    public static let noImpact = SurfaceFlags(rawValue: 0x10)

    /// Missiles leave no marks on it (`SURF_NOMARKS`).
    public static let noMarks = SurfaceFlags(rawValue: 0x20)

    /// It sounds and bleeds like flesh (`SURF_FLESH`).
    public static let flesh = SurfaceFlags(rawValue: 0x40)

    /// It is never drawn (`SURF_NODRAW`).
    public static let noDraw = SurfaceFlags(rawValue: 0x80)

    /// It guided the map compiler's first splits (`SURF_HINT`).
    public static let hint = SurfaceFlags(rawValue: 0x100)

    /// The map compiler ignored it (`SURF_SKIP`).
    public static let skip = SurfaceFlags(rawValue: 0x200)

    /// It has no lightmap (`SURF_NOLIGHTMAP`).
    public static let noLightmap = SurfaceFlags(rawValue: 0x400)

    /// The map compiler lit its vertices (`SURF_POINTLIGHT`).
    public static let pointLight = SurfaceFlags(rawValue: 0x800)

    /// Footsteps on it clank (`SURF_METALSTEPS`).
    public static let metalSteps = SurfaceFlags(rawValue: 0x1000)

    /// Footsteps on it are silent (`SURF_NOSTEPS`).
    public static let noSteps = SurfaceFlags(rawValue: 0x2000)

    /// Curved surfaces with it don't collide (`SURF_NONSOLID`).
    public static let nonSolid = SurfaceFlags(rawValue: 0x4000)

    /// It tinted light for the map compiler (`SURF_LIGHTFILTER`).
    public static let lightFilter = SurfaceFlags(rawValue: 0x8000)

    /// Its shadows followed its alpha in the map compiler (`SURF_ALPHASHADOW`).
    public static let alphaShadow = SurfaceFlags(rawValue: 0x1_0000)

    /// Dynamic lights don't reach it (`SURF_NODLIGHT`).
    public static let noDynamicLight = SurfaceFlags(rawValue: 0x2_0000)

    /// Walking on it raises dust (`SURF_DUST`).
    public static let dust = SurfaceFlags(rawValue: 0x4_0000)
}
