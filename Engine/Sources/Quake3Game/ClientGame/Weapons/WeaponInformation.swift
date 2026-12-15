// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// What the `cgame` has loaded to draw and hear a weapon (`weaponInfo_t`, `cg_local.h`).
///
/// ``NativeClientGame/registerWeapon(_:)`` fills one the first time a weapon is seen: its models, sounds,
/// icons, and how its shots look in flight.
///
/// ```swift
/// try registerWeapon(Weapon.rocketLauncher.rawValue)
/// let model = weapons[Int(Weapon.rocketLauncher.rawValue)].missileModel
/// ```
struct WeaponInformation: Sendable {
    /// A Boolean value that indicates whether the weapon's media are loaded.
    var isRegistered = false

    /// The index in `GameItem.all` of the weapon's item, or `nil` before it is loaded.
    var item: Int?

    /// The model of the hands that hold it in the player's own view.
    var handsModel: Int32 = 0

    /// The weapon's model.
    var weaponModel: Int32 = 0

    /// The model of the barrel that spins, or 0 for none.
    var barrelModel: Int32 = 0

    /// The model of its muzzle flash.
    var flashModel: Int32 = 0

    /// The centre of the weapon's model, which a pickup turns around.
    var weaponMidpoint = Vector3.zero

    /// The intensity of the light of its muzzle flash, or 0 for none.
    var flashLight: Float = 0

    /// The colour of that light.
    var flashLightColour = Vector3.zero

    /// The sounds it fires with, one picked at random from those that are not 0.
    var flashSounds = [Int32](repeating: 0, count: 4)

    /// Its icon.
    var weaponIcon: Int32 = 0

    /// Its ammunition's icon.
    var ammunitionIcon: Int32 = 0

    /// Its ammunition's model.
    var ammunitionModel: Int32 = 0

    /// The model of its shots in flight.
    var missileModel: Int32 = 0

    /// The sound its shots make in flight.
    var missileSound: Int32 = 0

    /// The trail its shots leave.
    var missileTrail = MissileTrail.none

    /// The intensity of the light its shots give, or 0 for none.
    var missileLight: Float = 0

    /// The colour of that light.
    var missileLightColour = Vector3.zero

    /// The render flags of its shots.
    var missileRenderEffects: Int32 = 0

    /// The shells it throws when it fires.
    var brass = BrassKind.none

    /// The radius of its trail's puffs.
    var trailRadius: Float = 0

    /// The life of its trail's puffs, in milliseconds.
    var trailTime: Float = 0

    /// The sound it makes while held, or 0 for none.
    var readySound: Int32 = 0

    /// The sound it makes while firing, or 0 for none.
    var firingSound: Int32 = 0

    /// A Boolean value that indicates whether its firing sound loops instead of playing with each shot.
    var isLoopFireSound = false
}

/// The trail a weapon's shots leave in flight (`missileTrailFunc`, `cg_weapons.c`).
///
/// ```swift
/// weapons[index].missileTrail = .rocket
/// ```
enum MissileTrail: Sendable {
    /// No trail.
    case none

    /// Smoke, or bubbles under water (`CG_RocketTrail`).
    case rocket

    /// Smoke as from a rocket, shorter (`CG_GrenadeTrail`).
    case grenade

    /// The plasma gun's glowing trail, drawn only when `cg_oldPlasma` is 0 (`CG_PlasmaTrail`).
    case plasma

    /// The grappling hook's beam (`CG_GrappleTrail`).
    case grapple
}

/// The shells a weapon throws when it fires (`ejectBrassFunc`, `cg_weapons.c`).
///
/// ```swift
/// weapons[index].brass = .machineGun
/// ```
enum BrassKind: Sendable {
    /// None.
    case none

    /// One shell (`CG_MachineGunEjectBrass`).
    case machineGun

    /// Two shotgun shells (`CG_ShotgunEjectBrass`).
    case shotgun
}

/// What the `cgame` has loaded to draw an item (`itemInfo_t`, `cg_local.h`).
///
/// ``NativeClientGame/registerItemVisuals(_:)`` fills one the first time an item is seen.
///
/// ```swift
/// let model = items[Int(state.modelIndex)].models[0]
/// ```
struct ItemInformation: Sendable {
    /// A Boolean value that indicates whether the item's media are loaded.
    var isRegistered = false

    /// The item's models, up to four (`MAX_ITEM_MODELS`).
    var models = [Int32](repeating: 0, count: 4)

    /// The item's icon.
    var icon: Int32 = 0
}
