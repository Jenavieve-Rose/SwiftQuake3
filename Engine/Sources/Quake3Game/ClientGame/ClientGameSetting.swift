// SPDX-License-Identifier: GPL-2.0-or-later

/// A console variable the native `cgame` module keeps a copy of (the `vmCvar_t` globals of `cg_main.c`).
///
/// ``NativeClientGame`` registers them at `CG_Init` in the order of `cvarTable`, which is the order of the cases,
/// and brings them up to date each frame. Each case's comment ends with the variable's name.
///
/// ```swift
/// let range = game.variable(.thirdPersonRange).value
/// ```
public enum ClientGameSetting: Int, CaseIterable, Sendable {
    /// Ignored; kept for debugging (`cg_ignore`).
    case ignore

    /// Whether picking up a better weapon selects it (`cg_autoswitch`).
    case autoSwitch

    /// Whether the view's own weapon is drawn (`cg_drawGun`).
    case drawGun

    /// The horizontal field of view while zoomed, in degrees (`cg_zoomfov`).
    case zoomFieldOfView

    /// The horizontal field of view, in degrees (`cg_fov`).
    case fieldOfView

    /// The size of the 3D view as a percentage of the screen, from 30 to 100 (`cg_viewsize`).
    case viewSize

    /// The distance between the eyes in stereo views (`cg_stereoSeparation`).
    case stereoSeparation

    /// How players' shadows are drawn: 0 none, 1 a blob, 2 and 3 by the renderer (`cg_shadows`).
    case shadows

    /// Whether bodies blown apart throw gibs (`cg_gibs`).
    case gibs

    /// Whether anything is drawn over the 3D view (`cg_draw2D`).
    case draw2D

    /// Whether the status bar is drawn (`cg_drawStatus`).
    case drawStatus

    /// Whether the level's time is drawn (`cg_drawTimer`).
    case drawTimer

    /// Whether the frame rate is drawn (`cg_drawFPS`).
    case drawFramesPerSecond

    /// Whether the snapshot number is drawn (`cg_drawSnapshot`).
    case drawSnapshot

    /// Whether the status bar draws models rather than flat icons (`cg_draw3dIcons`).
    case draw3DIcons

    /// Whether the status bar draws icons (`cg_drawIcons`).
    case drawIcons

    /// Whether low ammunition is warned of (`cg_drawAmmoWarning`).
    case drawAmmoWarning

    /// Whether the last attacker's head and name are drawn (`cg_drawAttacker`).
    case drawAttacker

    /// The crosshair's number, or 0 for none (`cg_drawCrosshair`).
    case drawCrosshair

    /// Whether the name of the player under the crosshair is drawn (`cg_drawCrosshairNames`).
    case drawCrosshairNames

    /// Whether medals are drawn (`cg_drawRewards`).
    case drawRewards

    /// The crosshair's size in 640 × 480 units (`cg_crosshairSize`).
    case crosshairSize

    /// Whether the crosshair is coloured by health (`cg_crosshairHealth`).
    case crosshairHealth

    /// How far right of centre the crosshair is (`cg_crosshairX`).
    case crosshairX

    /// How far below centre the crosshair is (`cg_crosshairY`).
    case crosshairY

    /// How long ejected shells last, in milliseconds, or 0 for none (`cg_brassTime`).
    case brassTime

    /// Whether items are drawn as flat sprites (`cg_simpleItems`).
    case simpleItems

    /// Whether marks such as bullet holes are left on walls (`cg_marks`).
    case marks

    /// Whether the lagometer is drawn (`cg_lagometer`).
    case lagometer

    /// How long a rail trail lasts, in milliseconds (`cg_railTrailTime`).
    case railTrailTime

    /// How far forward the view's weapon is moved (`cg_gunX`).
    case gunX

    /// How far left the view's weapon is moved (`cg_gunY`).
    case gunY

    /// How far up the view's weapon is moved (`cg_gunZ`).
    case gunZ

    /// How long a centred message stays, in seconds (`cg_centertime`).
    case centreTime

    /// How much running tips the view forward (`cg_runpitch`).
    case runPitch

    /// How much moving sideways rolls the view (`cg_runroll`).
    case runRoll

    /// How much the view bobs up and down when moving (`cg_bobup`).
    case bobUp

    /// How much the view bobs forward and back when moving (`cg_bobpitch`).
    case bobPitch

    /// How much the view bobs from side to side when moving (`cg_bobroll`).
    case bobRoll

    /// How fast a player's torso and legs turn to their direction (`cg_swingSpeed`).
    case swingSpeed

    /// Whether players' animations run (`cg_animspeed`).
    case animationSpeed

    /// Whether animation changes are printed (`cg_debuganim`).
    case debugAnimation

    /// Whether the player's position is printed (`cg_debugposition`).
    case debugPosition

    /// Whether events are printed (`cg_debugevents`).
    case debugEvents

    /// How long a prediction error takes to fade, in milliseconds (`cg_errordecay`).
    case errorDecay

    /// Whether the player's movement is shown only as the server sends it (`cg_nopredict`).
    case noPrediction

    /// Whether players stay in their first frame (`cg_noplayeranims`).
    case noPlayerAnimations

    /// Whether prediction errors are printed (`cg_showmiss`).
    case showMisses

    /// Whether footsteps are heard (`cg_footsteps`).
    case footsteps

    /// The chance from 0 to 1 that a machine-gun bullet draws a tracer (`cg_tracerchance`).
    case tracerChance

    /// A tracer's width (`cg_tracerwidth`).
    case tracerWidth

    /// A tracer's length (`cg_tracerlength`).
    case tracerLength

    /// How far behind the player the third-person view is (`cg_thirdPersonRange`).
    case thirdPersonRange

    /// The angle around the player of the third-person view, in degrees (`cg_thirdPersonAngle`).
    case thirdPersonAngle

    /// Whether the view is from behind the player (`cg_thirdPerson`).
    case thirdPerson

    /// How long team messages stay, in milliseconds (`cg_teamChatTime`).
    case teamChatTime

    /// How many team messages are drawn (`cg_teamChatHeight`).
    case teamChatHeight

    /// Whether every player is drawn with the local player's model (`cg_forceModel`).
    case forceModel

    /// Whether item pickups are shown before the server confirms them (`cg_predictItems`).
    case predictItems

    /// Whether new players' models load only when the scoreboard shows (`cg_deferPlayers`).
    case deferPlayers

    /// Where the team overlay is drawn, or 0 for nowhere (`cg_drawTeamOverlay`).
    case drawTeamOverlay

    /// Whether the server sends team overlay information (`teamoverlay`).
    case teamOverlay

    /// Whether the frame's snapshot numbers are printed (`cg_stats`).
    case statistics

    /// Whether a marker is drawn over team mates (`cg_drawFriend`).
    case drawFriend

    /// Whether only team messages are shown (`cg_teamChatsOnly`).
    case teamChatsOnly

    /// Whether voice chats are silent (`cg_noVoiceChats`).
    case noVoiceChats

    /// Whether voice chats show no text (`cg_noVoiceText`).
    case noVoiceText

    /// Whether every possible file is loaded and a missing one stops the game (`com_buildScript`).
    case buildScript

    /// Whether the client is paused (`cl_paused`).
    case paused

    /// Whether blood is shown (`com_blood`).
    case blood

    /// Whether clients move only when the server runs a frame (`g_synchronousClients`).
    case synchronousClients

    /// How many degrees the view turns about the player each step, or 0 (`cg_cameraOrbit`).
    case cameraOrbit

    /// The milliseconds between steps of the orbiting view (`cg_cameraOrbitDelay`).
    case cameraOrbitDelay

    /// The time scale that `timescale` moves towards (`cg_timescaleFadeEnd`).
    case timeScaleFadeEnd

    /// How fast `timescale` moves, per second, or 0 for not at all (`cg_timescaleFadeSpeed`).
    case timeScaleFadeSpeed

    /// The speed of time (`timescale`).
    case timeScale

    /// Whether points earned float up from where they were won (`cg_scorePlums`).
    case scorePlums

    /// Whether other players are extrapolated between snapshots (`cg_smoothClients`).
    case smoothClients

    /// Whether the camera mode is on (`com_cameraMode`).
    case cameraMode

    /// Whether movement runs in fixed steps (`pmove_fixed`).
    case fixedMovement

    /// The length of a fixed movement step in milliseconds (`pmove_msec`).
    case movementStep

    /// Whether taunts are silent (`cg_noTaunt`).
    case noTaunt

    /// Whether missiles leave no trails (`cg_noProjectileTrail`).
    case noProjectileTrail

    /// The scale of the small font (`ui_smallFont`).
    case smallFont

    /// The scale of the big font (`ui_bigFont`).
    case bigFont

    /// Whether rail trails are drawn as in 1.17, without the spiral (`cg_oldRail`).
    case oldRail

    /// Whether rocket trails are drawn as in 1.17 (`cg_oldRocket`).
    case oldRocket

    /// Whether plasma is drawn as in 1.17 (`cg_oldPlasma`).
    case oldPlasma

    /// How closely the lightning beam follows the view, from 0 to 1 (`cg_trueLightning`).
    case trueLightning
}
