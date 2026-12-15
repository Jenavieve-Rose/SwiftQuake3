// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// The native `cgame` module's state from frame to frame: time, snapshots, prediction and the view (the first
/// half of `cg_t`, `cg_local.h`).
///
/// ``NativeClientGame`` clears it at `CG_Init` and changes it each frame in `CG_DrawActiveFrame`. What the 2D
/// screen keeps, such as scores, centre prints and rewards, is in ``ClientGameScreen``; together they are id's
/// single structure.
///
/// ```swift
/// view.time = serverTime
/// if let snapshot = view.snapshot { draw(snapshot) }
/// ```
struct ClientGameView: Sendable {
    /// The number of frames drawn since the module loaded (`clientFrame`).
    var clientFrame: Int32 = 0

    /// The number of the client the snapshots are for (`clientNum`).
    var clientNumber: Int32 = 0

    /// A Boolean value that indicates whether a demo is playing (`demoPlayback`).
    var isDemoPlayback = false

    /// A Boolean value that indicates whether the frame is a level shot, drawn without the 2D screen (`levelShot`).
    var isLevelShot = false

    /// The number of frames for which no player model has been loaded since the last deferred one
    /// (`deferredPlayerLoading`).
    var deferredPlayerLoading: Int32 = 0

    /// A Boolean value that indicates whether `CG_Init` is loading the players, which loads every one at once
    /// (`loading`).
    var isLoading = false

    /// A Boolean value that indicates whether the intermission started, from `CS_INTERMISSION`
    /// (`intermissionStarted`).
    var isIntermissionStarted = false

    /// The number of the latest snapshot the client has (`latestSnapshotNum`).
    var latestSnapshotNumber: Int32 = 0

    /// The server time of the latest snapshot the client has (`latestSnapshotTime`).
    var latestSnapshotTime: Int32 = 0

    /// The snapshot being left, or `nil` before the first (`snap`).
    var snapshot: ClientGameSnapshot?

    /// The snapshot being moved to, or `nil` when there is none yet (`nextSnap`).
    var nextSnapshot: ClientGameSnapshot?

    /// How far the frame is from ``snapshot`` to ``nextSnapshot``, from 0 to 1 (`frameInterpolation`).
    var frameInterpolation: Float = 0

    /// A Boolean value that indicates whether the player teleported this frame, so nothing is smoothed
    /// (`thisFrameTeleport`).
    var isThisFrameTeleport = false

    /// A Boolean value that indicates whether ``nextSnapshot`` holds a teleport (`nextFrameTeleport`).
    var isNextFrameTeleport = false

    /// The milliseconds since the last frame (`frametime`).
    var frameTime: Int32 = 0

    /// The server time the frame shows (`time`).
    var time: Int32 = 0

    /// The server time of the last frame (`oldTime`).
    var oldTime: Int32 = 0

    /// The server time of the last prediction's physics (`physicsTime`).
    var physicsTime: Int32 = 0

    /// The time limit warnings given: bit 1 for five minutes, bit 2 for one, bit 4 for sudden death
    /// (`timelimitWarnings`).
    var timeLimitWarnings: Int32 = 0

    /// The frag limit warnings given: bit 1 for three frags, bit 2 for two, bit 4 for one (`fraglimitWarnings`).
    var fragLimitWarnings: Int32 = 0

    /// A Boolean value that indicates whether the map restarted, so the next snapshot is a teleport
    /// (`mapRestart`).
    var isMapRestart = false

    /// A Boolean value that indicates whether the view is from behind the player (`renderingThirdPerson`).
    var isRenderingThirdPerson = false

    /// A Boolean value that indicates whether the view is in hyperspace after a teleport, drawing no world
    /// (`hyperspace`).
    var isHyperspace = false

    /// The player as predicted for this frame (`predictedPlayerState`).
    var predictedPlayerState = PlayerState()

    /// A Boolean value that indicates whether ``predictedPlayerState`` holds a prediction (`validPPS`).
    var isPredictedPlayerStateValid = false

    /// The level time the prediction error started decaying (`predictedErrorTime`).
    var predictedErrorTime: Int32 = 0

    /// The prediction error still to decay (`predictedError`).
    var predictedError = Vector3()

    /// The event sequence the prediction has reached (`eventSequence`).
    var eventSequence: Int32 = 0

    /// The predicted events, in a ring of 16 by their sequence (`predictableEvents`).
    var predictableEvents = [Int32](repeating: 0, count: ClientGameView.predictedEventCount)

    /// The height the view stepped by, to smooth (`stepChange`).
    var stepChange: Float = 0

    /// The level time of the step (`stepTime`).
    var stepTime: Int32 = 0

    /// The change of the view's height from ducking, to smooth (`duckChange`).
    var duckChange: Float = 0

    /// The level time of the duck (`duckTime`).
    var duckTime: Int32 = 0

    /// How far the view dips on landing (`landChange`).
    var landChange: Float = 0

    /// The level time of the landing (`landTime`).
    var landTime: Int32 = 0

    /// The weapon the player selected, which the client sends in each command (`weaponSelect`).
    var weaponSelect: Int32 = 0

    /// The angles items spin by this frame (`autoAngles`).
    var autoAngles = Vector3()

    /// The axis of ``autoAngles`` (`autoAxis`).
    var autoAxis = Axis(forward: .zero, left: .zero, up: .zero)

    /// The angles quickly spinning things turn by this frame (`autoAnglesFast`).
    var autoAnglesFast = Vector3()

    /// The axis of ``autoAnglesFast`` (`autoAxisFast`).
    var autoAxisFast = Axis(forward: .zero, left: .zero, up: .zero)

    /// The view the frame renders (`refdef`).
    var renderView = RenderView()

    /// The angles of the axis of ``renderView`` (`refdefViewAngles`).
    var renderViewAngles = Vector3()

    /// A Boolean value that indicates whether the view is zoomed (`zoomed`).
    var isZoomed = false

    /// The level time the zoom last changed (`zoomTime`).
    var zoomTime: Int32 = 0

    /// The factor the mouse is slowed by while zoomed (`zoomSensitivity`).
    var zoomSensitivity: Float = 0

    /// The text the loading screen shows under the map's picture (`infoScreenText`).
    var infoScreenText = ""

    /// The bob's cycle, from the player state (`bobcycle`).
    var bobCycle: Int32 = 0

    /// The sine of the bob's phase (`bobfracsin`).
    var bobFractionSine: Float = 0

    /// The player's speed along the ground (`xyspeed`).
    var horizontalSpeed: Float = 0

    /// The level time the camera next orbits (`nextOrbitTime`).
    var nextOrbitTime: Int32 = 0

    /// The level time of the damage kick, as a float as id keeps it (`v_dmg_time`).
    var damageKickTime: Float = 0

    /// The pitch of the damage kick (`v_dmg_pitch`).
    var damageKickPitch: Float = 0

    /// The roll of the damage kick (`v_dmg_roll`).
    var damageKickRoll: Float = 0

    /// The angles the weapon's recoil kicks the view by; unused by baseq3 (`kick_angles`).
    var kickAngles = Vector3()

    /// The place the weapon's recoil kicks the view by; unused by baseq3 (`kick_origin`).
    var kickOrigin = Vector3()

    /// The model `testmodel` shows (`testModelEntity`).
    var testModelEntity = RenderEntity()

    /// The path of the model `testmodel` shows (`testModelName`).
    var testModelName = ""

    /// A Boolean value that indicates whether the test model is drawn as the gun (`testGun`).
    var isTestGun = false

    /// The size of the ring of predicted events (`MAX_PREDICTED_EVENTS`).
    static let predictedEventCount = 16
}
