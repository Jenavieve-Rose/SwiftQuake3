// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Loads a weapon's models, sounds and icons, and the effects only it uses, once
    /// (`CG_RegisterWeapon`, `cg_weapons.c`).
    ///
    /// The flash, barrel and hand models are found by replacing the weapon model's extension.
    ///
    /// - Parameter weapon: The weapon's number; 0 and numbers already loaded do nothing.
    /// - Throws: `EngineError.drop(_:)` when no item arms the weapon, or a sound can't be registered.
    mutating func registerWeapon(_ weapon: Int32) throws(EngineError) {
        guard weapon != 0, weapons.indices.contains(Int(weapon)), !weapons[Int(weapon)].isRegistered else { return }
        var information = WeaponInformation()
        information.isRegistered = true
        weapons[Int(weapon)] = information
        guard
            let itemIndex = GameItem.all.indices.dropFirst().first(where: {
                GameItem.all[$0].kind == .weapon && GameItem.all[$0].tag == weapon
            })
        else { throw error("Couldn't find weapon %i", .integer(weapon)) }
        information.item = itemIndex
        try registerItemVisuals(itemIndex)
        let item = GameItem.all[itemIndex]
        let worldModel = item.models.first ?? ""
        information.weaponModel = services.registerModel(worldModel)
        let bounds = services.modelBounds(information.weaponModel)
        information.weaponMidpoint = bounds.minimum + 0.5 * (bounds.maximum - bounds.minimum)
        information.weaponIcon = shader(item.icon ?? "")
        information.ammunitionIcon = shader(item.icon ?? "")
        if let ammunition = GameItem.all.dropFirst().first(where: { $0.kind == .ammunition && $0.tag == weapon }),
            let model = ammunition.models.first
        {
            information.ammunitionModel = services.registerModel(model)
        }
        let stem = String(gameBytes: Array(worldModel.gameBytes.prefix { $0 != UInt8(ascii: ".") }))
        information.flashModel = services.registerModel(Self.limited(stem + "_flash.md3", to: Self.pathCapacity))
        information.barrelModel = services.registerModel(Self.limited(stem + "_barrel.md3", to: Self.pathCapacity))
        information.handsModel = services.registerModel(Self.limited(stem + "_hand.md3", to: Self.pathCapacity))
        if information.handsModel == 0 {
            information.handsModel = services.registerModel("models/weapons2/shotgun/shotgun_hand.md3")
        }
        information.isLoopFireSound = false
        try registerWeaponEffects(Weapon(rawValue: weapon), into: &information)
        weapons[Int(weapon)] = information
    }

    /// Loads an item's models and icon once, and its weapon's media for a weapon
    /// (`CG_RegisterItemVisuals`, `cg_weapons.c`).
    ///
    /// - Parameter index: The item's index in `GameItem.all`.
    /// - Throws: `EngineError.drop(_:)` when `index` is out of range, or a weapon's media fail.
    mutating func registerItemVisuals(_ index: Int) throws(EngineError) {
        guard GameItem.all.indices.contains(index) else {
            throw error(
                "CG_RegisterItemVisuals: itemNum %d out of range [0-%d]", .integer(Int32(index)),
                .integer(Int32(GameItem.all.count - 1)))
        }
        if items[index].isRegistered { return }
        let item = GameItem.all[index]
        items[index].isRegistered = true
        items[index].models[0] = services.registerModel(item.models.first ?? "")
        items[index].icon = shader(item.icon ?? "")
        if item.kind == .weapon { try registerWeapon(item.tag) }
        if [.powerup, .health, .armour, .holdable].contains(item.kind), item.models.count > 1 {
            items[index].models[1] = services.registerModel(item.models[1])
        }
    }
}
