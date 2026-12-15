// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// What the native `cgame` module keeps of an entity between snapshots, to move and animate it smoothly
/// (`centity_t`, `cg_local.h`).
///
/// ``NativeClientGame`` has one for each entity number. A snapshot sets ``currentState`` and the next one
/// ``nextState``; each frame the module works out ``lerpOrigin`` and ``lerpAngles`` between them and draws the
/// entity there.
///
/// ```swift
/// let place = entities[Int(number)].lerpOrigin
/// ```
struct ClientEntity: Sendable {
    /// The entity as the current snapshot has it (`currentState`).
    var currentState = EntityState(number: 0)

    /// The entity as the next snapshot has it, if there is one (`nextState`).
    var nextState = EntityState(number: 0)

    /// Whether ``nextState`` is valid to move towards (`interpolate`).
    var isInterpolated = false

    /// Whether the current snapshot holds the entity (`currentValid`).
    var isCurrentValid = false

    /// The level time the weapon last fired, for its flash (`muzzleFlashTime`).
    var muzzleFlashTime: Int32 = 0

    /// The event last acted on, so that it runs once (`previousEvent`).
    var previousEvent: Int32 = 0

    /// Whether the entity jumped rather than moved since the last snapshot (`teleportFlag`).
    var teleportFlag: Int32 = 0

    /// The level time a missile's trail was last drawn to (`trailTime`).
    var trailTime: Int32 = 0

    /// The level time of the last dust puff, in *Team Arena* (`dustTrailTime`).
    var dustTrailTime: Int32 = 0

    /// A time for the entity's own use, such as an item's respawn or a skull trail (`miscTime`).
    var miscTime: Int32 = 0

    /// The level time the entity was last in a snapshot (`snapShotTime`).
    var snapshotTime: Int32 = 0

    /// A player's animation and weapon state (`pe`).
    var player = PlayerEntity()

    /// The level time the prediction error started decaying (`errorTime`).
    var errorTime: Int32 = 0

    /// The prediction error of the place (`errorOrigin`).
    var errorOrigin = Vector3()

    /// The prediction error of the angles (`errorAngles`).
    var errorAngles = Vector3()

    /// Whether the place is extrapolated past the snapshot rather than interpolated (`extrapolated`).
    var isExtrapolated = false

    /// The place before any smoothing (`rawOrigin`).
    var rawOrigin = Vector3()

    /// The angles before any smoothing (`rawAngles`).
    var rawAngles = Vector3()

    /// The end of a beam, such as the lightning gun's (`beamEnd`).
    var beamEnd = Vector3()

    /// The place drawn this frame (`lerpOrigin`).
    var lerpOrigin = Vector3()

    /// The angles drawn this frame (`lerpAngles`).
    var lerpAngles = Vector3()
}

/// A player's animation and weapon state, kept from frame to frame (`playerEntity_t`, `cg_local.h`).
///
/// ```swift
/// entities[number].player.painTime = view.time
/// ```
struct PlayerEntity: Sendable {
    /// The legs' animation (`legs`).
    var legs = LerpFrame()

    /// The torso's animation (`torso`).
    var torso = LerpFrame()

    /// The carried flag's animation (`flag`).
    var flag = LerpFrame()

    /// The level time the player was last hurt (`painTime`).
    var painTime: Int32 = 0

    /// Which way the last pain twitched the head: 0 or 1 (`painDirection`).
    var painDirection: Int32 = 0

    /// A Boolean value that indicates whether the lightning gun is firing, so that its looping sound plays
    /// instead of a shot's (`lightningFiring`).
    var isLightningFiring = false

    /// Where the last rail shot hit (`railgunImpact`).
    var railgunImpact = Vector3()

    /// Whether the rail flash shows (`railgunFlash`).
    var isRailgunFlashing = false

    /// The machine gun's barrel angle, in degrees (`barrelAngle`).
    var barrelAngle: Float = 0

    /// The level time the barrel's spin last changed (`barrelTime`).
    var barrelTime: Int32 = 0

    /// Whether the barrel spins (`barrelSpinning`).
    var isBarrelSpinning = false
}

/// Where a model is in its animation (`lerpFrame_t`, `cg_local.h`).
///
/// ```swift
/// entity.frame = lerp.frame
/// entity.oldFrame = lerp.oldFrame
/// entity.backLerp = lerp.backLerp
/// ```
struct LerpFrame: Sendable {
    /// The frame being left (`oldFrame`).
    var oldFrame: Int32 = 0

    /// The level time ``oldFrame`` was reached (`oldFrameTime`).
    var oldFrameTime: Int32 = 0

    /// The frame being moved to (`frame`).
    var frame: Int32 = 0

    /// The level time ``frame`` will be reached (`frameTime`).
    var frameTime: Int32 = 0

    /// How far from ``frame`` back to ``oldFrame``, from 0 to 1 (`backlerp`).
    var backLerp: Float = 0

    /// The yaw the part faces, in degrees (`yawAngle`).
    var yawAngle: Float = 0

    /// Whether the yaw is turning (`yawing`).
    var isYawing = false

    /// The pitch the part faces, in degrees (`pitchAngle`).
    var pitchAngle: Float = 0

    /// Whether the pitch is turning (`pitching`).
    var isPitching = false

    /// The animation's number, with ``Animation/toggleBit`` (`animationNumber`).
    var animationNumber: Int32 = 0

    /// The animation, as an index into the model's animations, or `nil` (`animation`).
    var animation: Int?

    /// The level time the animation's first frame is exact (`animationTime`).
    var animationTime: Int32 = 0
}
