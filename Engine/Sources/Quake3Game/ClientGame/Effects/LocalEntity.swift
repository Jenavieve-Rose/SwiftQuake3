// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// A short-lived thing the client draws by itself: smoke, an explosion, a gib, a score (`localEntity_t`,
/// `cg_local.h`).
///
/// The `cgame` makes local entities for effects the server never sends, through
/// ``LocalEntityPool/allocate()``, and draws them each frame until their ``endTime``.
///
/// ```swift
/// let index = localEntities.allocate()
/// localEntities[index].kind = .explosion
/// localEntities[index].endTime = view.time + 600
/// ```
struct LocalEntity: Sendable {
    /// How the entity is drawn and moves.
    var kind = LocalEntityKind.mark

    /// The entity's options, a set of ``LocalEntityFlags`` bits.
    var flags = LocalEntityFlags()

    /// When the entity was made, in client milliseconds.
    var startTime: Int32 = 0

    /// When the entity goes away, in client milliseconds.
    var endTime: Int32 = 0

    /// When a fading-in entity is fully shown, or 0 for one that starts shown.
    var fadeInTime: Int32 = 0

    /// One over the entity's life in milliseconds, so that the remaining life times it runs from 1 to 0.
    var lifeRate: Float = 0

    /// How the entity moves.
    var position = Trajectory()

    /// How the entity turns, for one that tumbles.
    var angles = Trajectory()

    /// The fraction of its speed a bouncing entity keeps.
    var bounceFactor: Float = 0

    /// The entity's red, green, blue and alpha, each from 0 to 1.
    var colour = SIMD4<Float>(repeating: 0)

    /// The entity's size; for a score, the score.
    var radius: Float = 0

    /// The intensity of the light the entity gives, or 0 for none.
    var light: Float = 0

    /// The colour of that light.
    var lightColour = Vector3.zero

    /// The mark a fragment leaves when it first bounces.
    var markType = LocalMarkType.none

    /// The sound a fragment makes when it first bounces.
    var bounceSoundType = LocalBounceSound.none

    /// What the renderer is given.
    var renderEntity = RenderEntity()
}

/// How a local entity is drawn and moves (`leType_t`, `cg_local.h`).
///
/// It is ``LocalEntity/kind``; `CG_AddLocalEntities` picks the drawing for each.
///
/// ```swift
/// localEntities[index].kind = .fallScaleFade
/// ```
enum LocalEntityKind: Int32, Sendable {
    /// Nothing drawn (`LE_MARK`).
    case mark

    /// A model drawn as it is, with an optional light (`LE_EXPLOSION`).
    case explosion

    /// A sprite that grows and fades, with an optional light (`LE_SPRITE_EXPLOSION`).
    case spriteExplosion

    /// A gib or shell that bounces and sinks (`LE_FRAGMENT`).
    case fragment

    /// A sprite that moves, grows and fades (`LE_MOVE_SCALE_FADE`).
    case moveScaleFade

    /// A sprite that falls, grows and fades (`LE_FALL_SCALE_FADE`).
    case fallScaleFade

    /// A model whose colour fades to black (`LE_FADE_RGB`).
    case fadeColour

    /// A sprite that grows and fades where it is (`LE_SCALE_FADE`).
    case scaleFade

    /// A score that rises over a player (`LE_SCOREPLUM`).
    case scorePlum
}

/// The options of a local entity (`LEF_*`, `cg_local.h`).
///
/// ```swift
/// localEntities[index].flags.insert(.tumbles)
/// ```
struct LocalEntityFlags: OptionSet, Sendable {
    /// The bits.
    var rawValue: Int32

    /// A puff keeps its size instead of growing (`LEF_PUFF_DONT_SCALE`).
    static let keepsSize = LocalEntityFlags(rawValue: 0x0001)

    /// A fragment turns as it flies (`LEF_TUMBLE`).
    static let tumbles = LocalEntityFlags(rawValue: 0x0002)

    /// The first sound option (`LEF_SOUND1`), unused in baseq3.
    static let firstSound = LocalEntityFlags(rawValue: 0x0004)

    /// The second sound option (`LEF_SOUND2`), unused in baseq3.
    static let secondSound = LocalEntityFlags(rawValue: 0x0008)
}

/// The mark a fragment leaves where it first bounces (`leMarkType_t`, `cg_local.h`).
///
/// ```swift
/// localEntities[index].markType = .blood
/// ```
enum LocalMarkType: Int32, Sendable {
    /// No mark (`LEMT_NONE`).
    case none

    /// A burn (`LEMT_BURN`).
    case burn

    /// Blood (`LEMT_BLOOD`).
    case blood
}

/// The sound a fragment makes when it first bounces (`leBounceSoundType_t`, `cg_local.h`).
///
/// ```swift
/// localEntities[index].bounceSoundType = .blood
/// ```
enum LocalBounceSound: Int32, Sendable {
    /// No sound (`LEBS_NONE`).
    case none

    /// A gib's bounce, which also leaves a trail of blood (`LEBS_BLOOD`).
    case blood

    /// A shell's bounce, silent in 1.32b (`LEBS_BRASS`).
    case brass
}
