// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A player model shown in a menu, animated as the player settings and the single-player menus show it
/// (`playerInfo_t`, `ui_local.h`).
///
/// A menu keeps one in its own state. ``NativeUserInterface/setPlayerModel(_:to:)`` loads a model and skin into
/// it, ``NativeUserInterface/setPlayerInformation(_:legsAnimation:torsoAnimation:viewAngles:moveAngles:weapon:isChatting:)``
/// says what it does, and ``NativeUserInterface/drawPlayer(x:y:width:height:player:time:)`` draws it each frame.
/// Weapons are `weapon_t` numbers (``Weapon`` raw values) because id stores -1 for "no change".
///
/// ```swift
/// var player = PlayerModel()
/// try setPlayerModel(&player, to: "sarge/default")
/// try drawPlayer(x: 400, y: 100, width: 220, height: 280, player: &player, time: realTime / 2)
/// ```
struct PlayerModel {
    /// The legs' model (`legsModel`).
    var legsModel: Int32 = 0

    /// The legs' skin (`legsSkin`).
    var legsSkin: Int32 = 0

    /// The legs' animation (`legs`).
    var legs = LerpFrame()

    /// The torso's model (`torsoModel`).
    var torsoModel: Int32 = 0

    /// The torso's skin (`torsoSkin`).
    var torsoSkin: Int32 = 0

    /// The torso's animation (`torso`).
    var torso = LerpFrame()

    /// The head's model (`headModel`).
    var headModel: Int32 = 0

    /// The head's skin (`headSkin`).
    var headSkin: Int32 = 0

    /// The model's animations from its `animation.cfg`, by ``Animation`` number (`animations`).
    var animations = [AnimationRange](
        repeating: AnimationRange(), count: Int(Animation.modelAnimationCount.rawValue))

    /// The weapon's model (`weaponModel`).
    var weaponModel: Int32 = 0

    /// The weapon's spinning barrel, or 0 (`barrelModel`).
    var barrelModel: Int32 = 0

    /// The weapon's muzzle flash (`flashModel`).
    var flashModel: Int32 = 0

    /// The colour of the muzzle flash's light, red, green and blue from 0 to 1 (`flashDlightColor`).
    var flashLightColour = Vector3()

    /// The time the muzzle flash shows until, in the module's clock (`muzzleFlashTime`).
    var muzzleFlashTime: Int32 = 0

    /// Where the head looks: pitch, yaw and roll in degrees (`viewAngles`).
    var viewAngles = Vector3()

    /// Where the legs walk: pitch, yaw and roll in degrees (`moveAngles`).
    var moveAngles = Vector3()

    /// The weapon in the hand (`currentWeapon`).
    var currentWeapon: Int32 = 0

    /// The legs' animation, with ``Animation/toggleBit`` flipped each time it restarts (`legsAnim`).
    var legsAnimation: Int32 = 0

    /// The torso's animation, with the toggle bit (`torsoAnim`).
    var torsoAnimation: Int32 = 0

    /// The weapon wanted in the hand (`weapon`).
    var weapon: Int32 = 0

    /// The weapon last chosen (`lastWeapon`).
    var lastWeapon: Int32 = 0

    /// The weapon to change to when ``weaponTimer`` passes, or -1 (`pendingWeapon`).
    var pendingWeapon: Int32 = 0

    /// The time the pending weapon is taken (`weaponTimer`).
    var weaponTimer: Int32 = 0

    /// The legs' animation after the current one ends, or 0 (`pendingLegsAnim`).
    var pendingLegsAnimation: Int32 = 0

    /// The milliseconds left of the torso's timed animation (`torsoAnimationTimer`).
    var torsoAnimationTimer: Int32 = 0

    /// The torso's animation after the current one ends, or 0 (`pendingTorsoAnim`).
    var pendingTorsoAnimation: Int32 = 0

    /// The milliseconds left of the legs' timed animation (`legsAnimationTimer`).
    var legsAnimationTimer: Int32 = 0

    /// A Boolean value that indicates whether a chat balloon floats over the head (`chat`).
    var isChatting = false

    /// A Boolean value that indicates whether the model was just loaded, so the next information starts its
    /// animations afresh (`newModel`).
    var isNewModel = false

    /// A Boolean value that indicates whether the machine gun's barrel spins (`barrelSpinning`).
    var isBarrelSpinning = false

    /// The barrel's angle, in degrees, when it last started or stopped (`barrelAngle`).
    var barrelAngle: Float = 0

    /// The time the barrel last started or stopped (`barrelTime`).
    var barrelTime: Int32 = 0

    /// The weapon whose models are loaded, which is the machine gun or none when the wanted one has no model
    /// (`realWeapon`).
    var realWeapon: Int32 = 0
}

extension NativeUserInterface {
    /// The milliseconds of a gesture (`UI_TIMER_GESTURE`, `ui_players.c`).
    static let gestureTime: Int32 = 2300

    /// The milliseconds of a jump (`UI_TIMER_JUMP`).
    static let jumpTime: Int32 = 1000

    /// The milliseconds of a landing (`UI_TIMER_LAND`).
    static let landTime: Int32 = 130

    /// The milliseconds of each half of a weapon change (`UI_TIMER_WEAPON_SWITCH`).
    static let weaponSwitchTime: Int32 = 300

    /// The milliseconds of an attack (`UI_TIMER_ATTACK`).
    static let attackTime: Int32 = 500

    /// The milliseconds a muzzle flash shows (`UI_TIMER_MUZZLE_FLASH`).
    static let muzzleFlashDuration: Int32 = 20

    /// The milliseconds before a chosen weapon is taken (`UI_TIMER_WEAPON_DELAY`).
    static let weaponDelay: Int32 = 250

    /// The height of a jump, in the model's units (`JUMP_HEIGHT`).
    static let jumpHeightMaximum: Float = 56

    /// How fast the torso and legs turn, in degrees a millisecond (`SWINGSPEED`).
    static let swingSpeed: Float = 0.3

    /// How fast the barrel spins, in degrees a millisecond (`SPIN_SPEED`).
    static let spinSpeed: Float = 0.9

    /// The milliseconds the barrel takes to stop (`COAST_TIME`).
    static let coastTime: Int32 = 1000

    /// The most bytes of an `animation.cfg`, less one (the `text` buffer of `UI_ParseAnimationFile`).
    static let animationFileCapacity = 20000
}
