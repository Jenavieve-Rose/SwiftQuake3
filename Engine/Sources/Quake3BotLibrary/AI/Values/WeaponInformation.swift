// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_ai_weap.h (`weaponinfo_t`, `projectileinfo_t`, `WFL_*`, `PFL_*`, `DAMAGETYPE_*`)

public import Quake3Foundation

/// A weapon as the weapon AI's configuration describes it (`weaponinfo_t`, `be_ai_weap.h`).
///
/// The weapon AI reads every weapon from `botfiles/weapons.c` and hands a copy out with `BotGetWeaponInfo`; the
/// game's AI aims with ``speed``, ``projectile`` and the spreads, and picks a weapon to activate a button or jump
/// with.
///
/// ```swift
/// let weapon = try weaponInformation(state.weaponState, weapon: state.weapon)
/// if weapon.speed > 0 { aim = predicted(enemy, after: distance / weapon.speed) }
/// ```
public struct WeaponInformation: Sendable, Equatable {
    /// A Boolean value that indicates whether the configuration has this weapon (`valid`).
    public var isValid = false

    /// The weapon's number (`number`).
    public var number: Int32 = 0

    /// The weapon's name (`name`).
    public var name = ""

    /// The weapon's model (`model`).
    public var model = ""

    /// The weapon's level (`level`).
    public var level: Int32 = 0

    /// The weapon's index in the weight configuration (`weaponindex`).
    public var weaponIndex: Int32 = 0

    /// How the weapon fires (`flags`).
    public var flags = WeaponFlags()

    /// The name of the projectile it fires (`projectile`).
    public var projectileName = ""

    /// How many projectiles one shot fires (`numprojectiles`).
    public var projectileCount: Int32 = 0

    /// The horizontal spread, in degrees (`hspread`).
    public var horizontalSpread: Float = 0

    /// The vertical spread, in degrees (`vspread`).
    public var verticalSpread: Float = 0

    /// The projectile's speed, in units a second, or 0 for an instant hit (`speed`).
    public var speed: Float = 0

    /// The projectile's acceleration (`acceleration`).
    public var acceleration: Float = 0

    /// The recoil (`recoil`).
    public var recoil = Vector3.zero

    /// Where the projectile starts, from the player (`offset`).
    public var offset = Vector3.zero

    /// The angle the projectile starts at, from the view (`angleoffset`).
    public var angleOffset = Vector3.zero

    /// Extra upward speed the projectile gets (`extrazvelocity`).
    public var extraUpwardSpeed: Float = 0

    /// How much ammunition one shot uses (`ammoamount`).
    public var ammoAmount: Int32 = 0

    /// The inventory index of the ammunition (`ammoindex`).
    public var ammoIndex: Int32 = 0

    /// The time it takes to bring the weapon up (`activate`).
    public var activateTime: Float = 0

    /// The time between shots (`reload`).
    public var reloadTime: Float = 0

    /// The time the weapon takes to spin up (`spinup`).
    public var spinUpTime: Float = 0

    /// The time the weapon takes to spin down (`spindown`).
    public var spinDownTime: Float = 0

    /// The projectile it fires (`proj`).
    public var projectile = ProjectileInformation()

    /// Creates the information of a weapon the configuration doesn't have.
    public init() {}
}

/// A projectile as the weapon AI's configuration describes it (`projectileinfo_t`, `be_ai_weap.h`).
///
/// Each ``WeaponInformation`` carries the one its weapon fires; the game's AI reads ``damageType`` and
/// ``radius`` to aim at the feet or keep its distance.
///
/// ```swift
/// if weapon.projectile.damageType.contains(.radial) { aim.z -= 16 }
/// ```
public struct ProjectileInformation: Sendable, Equatable {
    /// The projectile's name (`name`).
    public var name = ""

    /// The projectile's model (`model`).
    public var model = ""

    /// How the projectile behaves (`flags`).
    public var flags = ProjectileFlags()

    /// The projectile's gravity (`gravity`).
    public var gravity: Float = 0

    /// The damage it does (`damage`).
    public var damage: Int32 = 0

    /// The radius of its splash damage (`radius`).
    public var radius: Float = 0

    /// The damage it does to what it sees (`visdamage`).
    public var visibleDamage: Int32 = 0

    /// How it does damage (`damagetype`).
    public var damageType = ProjectileDamageType()

    /// The health it gives (`healthinc`).
    public var healthIncrease: Int32 = 0

    /// How hard it pushes (`push`).
    public var push: Float = 0

    /// The time before it explodes (`detonation`).
    public var detonation: Float = 0

    /// How much it bounces (`bounce`).
    public var bounce: Float = 0

    /// The friction of its bounce (`bouncefric`).
    public var bounceFriction: Float = 0

    /// The speed below which it stops bouncing (`bouncestop`).
    public var bounceStop: Float = 0

    /// Creates a projectile with everything zero.
    public init() {}
}

/// How a weapon fires (`WFL_*`, `be_ai_weap.h`).
///
/// ```swift
/// if weapon.flags.contains(.fireReleased) { holdAttack = false }
/// ```
public struct WeaponFlags: OptionSet, Sendable, Hashable {
    /// The bits as the configuration gives them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The weapon fires when the key is let go (`WFL_FIRERELEASED`).
    public static let fireReleased = WeaponFlags(rawValue: 1)
}

/// How a projectile behaves (`PFL_*`, `be_ai_weap.h`).
///
/// ```swift
/// if weapon.projectile.flags.contains(.windowDamage) { aimThroughWindows = true }
/// ```
public struct ProjectileFlags: OptionSet, Sendable, Hashable {
    /// The bits as the configuration gives them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The projectile damages through windows (`PFL_WINDOWDAMAGE`).
    public static let windowDamage = ProjectileFlags(rawValue: 1)

    /// The projectile returns to its owner (`PFL_RETURN`).
    public static let returns = ProjectileFlags(rawValue: 2)
}

/// How a projectile does damage (`DAMAGETYPE_*`, `be_ai_weap.h`).
///
/// ```swift
/// let splashes = weapon.projectile.damageType.contains(.radial)
/// ```
public struct ProjectileDamageType: OptionSet, Sendable, Hashable {
    /// The bits as the configuration gives them.
    public let rawValue: Int32

    /// Creates a damage type from its bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Damage where it hits (`DAMAGETYPE_IMPACT`).
    public static let impact = ProjectileDamageType(rawValue: 1)

    /// Damage around where it explodes (`DAMAGETYPE_RADIAL`).
    public static let radial = ProjectileDamageType(rawValue: 2)

    /// Damage to everything the projectile sees (`DAMAGETYPE_VISIBLE`).
    public static let visible = ProjectileDamageType(rawValue: 4)
}
