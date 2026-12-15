// SPDX-License-Identifier: GPL-2.0-or-later

/// What a render entity draws (`refEntityType_t`, `tr_types.h`).
///
/// The raw value is ``RenderEntity/type``.
///
/// ```swift
/// var sprite = RenderEntity()
/// sprite.type = RenderEntityKind.sprite.rawValue
/// ```
enum RenderEntityKind: Int32 {
    /// A model (`RT_MODEL`).
    case model

    /// A polygon, never drawn this way (`RT_POLY`).
    case polygon

    /// A square that faces the viewer (`RT_SPRITE`).
    case sprite

    /// A beam from the origin to the old origin (`RT_BEAM`).
    case beam

    /// A railgun shot's core (`RT_RAIL_CORE`).
    case railCore

    /// A railgun shot's rings (`RT_RAIL_RINGS`).
    case railRings

    /// A lightning gun's bolt (`RT_LIGHTNING`).
    case lightning

    /// A portal's surface, seen from its camera (`RT_PORTALSURFACE`).
    case portalSurface
}

/// The flags that change how a render entity is drawn (`RF_*`, `tr_types.h`), for ``RenderEntity/effects``.
///
/// ```swift
/// entity.effects |= RenderFlags.thirdPerson
/// ```
enum RenderFlags {
    /// Always lit at least a little (`RF_MINLIGHT`).
    static let minimumLight: Int32 = 1

    /// Drawn only when the view is not the entity's own (`RF_THIRD_PERSON`).
    static let thirdPerson: Int32 = 2

    /// Drawn only in the view that is the entity's own (`RF_FIRST_PERSON`).
    static let firstPerson: Int32 = 4

    /// Drawn in front of the world, as a gun is (`RF_DEPTHHACK`).
    static let depthHack: Int32 = 8

    /// Casts no shadow (`RF_NOSHADOW`).
    static let noShadow: Int32 = 64

    /// Lit at ``RenderEntity/lightingOrigin`` instead of its origin (`RF_LIGHTING_ORIGIN`).
    static let lightingOrigin: Int32 = 128

    /// Casts its shadow on ``RenderEntity/shadowPlane`` (`RF_SHADOW_PLANE`).
    static let shadowPlane: Int32 = 256

    /// Its frames wrap around instead of stopping at the last (`RF_WRAP_FRAMES`).
    static let wrapFrames: Int32 = 512
}

/// The flags of a scene's view (`RDF_*`, `tr_types.h`), for ``RenderView/flags``.
///
/// ```swift
/// view.flags = RenderViewFlags.noWorldModel
/// ```
enum RenderViewFlags {
    /// The view draws no world, as a model in the 2D interface (`RDF_NOWORLDMODEL`).
    static let noWorldModel: Int32 = 1

    /// The view is in hyperspace, where only a flash is drawn (`RDF_HYPERSPACE`).
    static let hyperspace: Int32 = 4
}

extension RenderEntity {
    /// Returns the byte the bytecode stores when it puts a float into a colour byte.
    ///
    /// The bytecode turns the float into an integer, dropping the fraction, then keeps its low 8 bits.
    ///
    /// ```swift
    /// entity.shaderColour.w = RenderEntity.colourByte(255 * 0.5)  // 127
    /// ```
    ///
    /// - Parameter value: The value.
    /// - Returns: The byte.
    static func colourByte(_ value: Float) -> UInt8 { UInt8(truncatingIfNeeded: Int32(truncating: value)) }
}
