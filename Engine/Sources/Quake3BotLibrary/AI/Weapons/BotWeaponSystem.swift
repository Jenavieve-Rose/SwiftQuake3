// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weap.c (`weaponconfig_t`, `bot_weaponstate_t`, `botweaponstates`, `weaponconfig`)

import Quake3Foundation

/// The weapon AI's state: the weapons every bot knows about and each bot's weapon weights.
///
/// ``BotLibrary/setUpWeapons(world:)`` reads the weapon configuration (`weapons.c`) when the library is set up;
/// the game then allocates a weapon state for each bot (``BotLibrary/allocateWeaponState()``), loads the bot's
/// weapon weights into it (``BotLibrary/loadWeaponWeights(_:file:world:)``), and asks it which weapon fights best
/// with the bot's inventory (``BotLibrary/chooseBestFightWeapon(_:inventory:world:)``). id kept the same in two
/// globals of `be_ai_weap.c`; here it is a value the ``BotLibrary`` owns.
///
/// ```swift
/// let state = library.allocateWeaponState()
/// _ = library.loadWeaponWeights(state, file: "bots/sarge_w.c", world: world)
/// let weapon = library.chooseBestFightWeapon(state, inventory: inventory, world: world)
/// ```
public struct BotWeaponSystem: Sendable {
    /// The most weapon states at once, one for each client (`MAX_CLIENTS`).
    public static let maximumStates = 64

    /// The weapons, indexed by weapon number, or `nil` before setup or when the configuration failed to load
    /// (`weaponconfig`).
    public var configuration: WeaponConfiguration?

    /// The weapon states by handle; index 0 is never used, as id's handles start at 1 (`botweaponstates`).
    var states = [BotWeaponState?](repeating: nil, count: maximumStates + 1)

    /// Creates a weapon AI with no configuration and no states.
    public init() {}

    /// Returns the state a handle names, printing id's fatal message when there is none
    /// (`BotWeaponStateFromHandle`).
    ///
    /// id's message calls it a move state; the text is kept.
    ///
    /// - Parameters:
    ///   - handle: The handle, 1 to ``maximumStates``.
    ///   - print: Prints a message.
    /// - Returns: The state, or `nil` for a handle out of range or not allocated.
    func state(_ handle: Int32, print: (BotPrintKind, String) -> Void) -> BotWeaponState? {
        guard handle > 0 && handle <= Int32(Self.maximumStates) else {
            print(.fatal, "move state handle \(handle) out of range\n")
            return nil
        }
        guard let state = states[Int(handle)] else {
            print(.fatal, "invalid move state \(handle)\n")
            return nil
        }
        return state
    }
}

/// One bot's weapon weights (`bot_weaponstate_t`).
///
/// The weights come from the bot's weapon weight file; ``weightIndex`` maps each weapon number of the
/// configuration to the weight named like the weapon.
struct BotWeaponState: Sendable {
    /// The bot's weapon weights, or `nil` before they load (`weaponweightconfig`).
    var weights: WeightConfigurationHandle?

    /// For each weapon number, the number of the weight with the weapon's name, or -1 for none
    /// (`weaponweightindex`).
    var weightIndex: [Int32] = []
}

/// The weapons and projectiles the weapon configuration file describes (`weaponconfig_t`).
///
/// ``weapons`` always has `max_weaponinfo` entries, indexed by weapon number; a number the file doesn't describe
/// is not ``WeaponInformation/isValid``. Each valid weapon carries a copy of its projectile.
public struct WeaponConfiguration: Sendable, Equatable {
    /// The weapons by number (`weaponinfo`, `numweapons`).
    public var weapons: [WeaponInformation]

    /// The projectiles, in the file's order (`projectileinfo`, `numprojectiles`).
    public var projectiles: [ProjectileInformation] = []

    /// Creates a configuration with room for a number of weapons, none of them valid.
    ///
    /// - Parameter weaponCount: The number of weapon numbers (`max_weaponinfo`).
    init(weaponCount: Int) {
        weapons = Array(repeating: WeaponInformation(), count: weaponCount)
    }
}
