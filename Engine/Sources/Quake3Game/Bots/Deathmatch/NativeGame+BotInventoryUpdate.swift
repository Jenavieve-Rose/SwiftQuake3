// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotChooseWeapon`, `BotSetupForMovement`, `BotCheckItemPickup`, `BotUpdateInventory`,
// `BotUpdateBattleInventory`, `BotBattleUseItems`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

// MARK: - 14.9b: inventory and weapons

extension NativeGame {
    /// The weapons and the inventory slots that say whether the bot has them.
    ///
    /// The order is `BotUpdateInventory`'s.
    static let inventoryWeapons: [(slot: Int, weapon: Weapon)] = [
        (BotInventory.gauntlet, .gauntlet), (BotInventory.shotgun, .shotgun), (BotInventory.machineGun, .machineGun),
        (BotInventory.grenadeLauncher, .grenadeLauncher), (BotInventory.rocketLauncher, .rocketLauncher),
        (BotInventory.lightningGun, .lightningGun), (BotInventory.railgun, .railgun),
        (BotInventory.plasmaGun, .plasmaGun), (BotInventory.bfg, .bfg), (BotInventory.grapplingHook, .grapplingHook),
    ]

    /// The weapons and the inventory slots that hold their ammunition.
    ///
    /// The order is `BotUpdateInventory`'s.
    static let inventoryAmmunition: [(slot: Int, weapon: Weapon)] = [
        (BotInventory.shells, .shotgun), (BotInventory.bullets, .machineGun),
        (BotInventory.grenades, .grenadeLauncher), (BotInventory.cells, .plasmaGun),
        (BotInventory.lightningAmmunition, .lightningGun), (BotInventory.rockets, .rocketLauncher),
        (BotInventory.slugs, .railgun), (BotInventory.bfgAmmunition, .bfg),
    ]

    /// The powerups and the inventory slots that say whether the bot has them.
    ///
    /// The order is `BotUpdateInventory`'s.
    static let inventoryPowerups: [(slot: Int, powerup: Powerup)] = [
        (BotInventory.quad, .quad), (BotInventory.environmentSuit, .battleSuit), (BotInventory.haste, .haste),
        (BotInventory.invisibility, .invisibility), (BotInventory.regeneration, .regeneration),
        (BotInventory.flight, .flight), (BotInventory.redFlag, .redFlag), (BotInventory.blueFlag, .blueFlag),
    ]

    /// Picks the weapon a bot fights with and selects it (`BotChooseWeapon`).
    ///
    /// While a weapon is being raised or lowered the bot keeps selecting the one it chose; otherwise the weapon AI
    /// picks the best for its inventory, and a change of weapon is timed.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func chooseWeapon(_ client: Int) throws(EngineError) {
        let weaponState = bots.states[client].currentPlayerState.weaponState
        if weaponState == WeaponState.raising.rawValue || weaponState == WeaponState.dropping.rawValue {
            try botSelectWeapon(client, bots.states[client].weapon)
            return
        }
        let weapon = try chooseBestBotFightWeapon(
            bots.states[client].weaponState, inventory: bots.states[client].inventory)
        if bots.states[client].weapon != weapon { bots.states[client].timers.weaponChange = bots.floatTime }
        bots.states[client].weapon = weapon
        try botSelectWeapon(client, weapon)
    }

    /// Gives the bot's move state where the bot is and how it moves this frame (`BotSetupForMovement`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func setUpForMovement(_ client: Int) throws(EngineError) {
        let state = bots.states[client]
        let player = state.currentPlayerState
        let flags = MovementFlags(rawValue: player.movementFlags)
        var move = BotInitialMove()
        move.origin = player.origin
        move.velocity = player.velocity
        move.viewOffset = Vector3(0, 0, Float(player.viewHeight))
        move.entity = Int32(state.entity)
        move.client = Int32(client)
        move.thinkTime = state.thinkTime
        if player.groundEntity != GameRules.noEntity { move.addedFlags.insert(.onGround) }
        if flags.contains(.knockback), player.movementTime > 0 { move.addedFlags.insert(.teleported) }
        if flags.contains(.waterJump), player.movementTime > 0 { move.addedFlags.insert(.waterJump) }
        move.presence = flags.contains(.ducked) ? AASPresence.crouch.rawValue : AASPresence.normal.rawValue
        if state.walker > 0.5 { move.addedFlags.insert(.walk) }
        move.viewAngles = state.viewAngles
        try initialiseBotMoveState(state.moveState, move)
    }

    /// Reacts to the items a bot has just picked up (`BotCheckItemPickup`).
    ///
    /// Only Team Arena's game reacts, to its persistent powerups and holdable items; in Quake III Arena's game the
    /// function is empty, so this does nothing.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - oldInventory: The inventory before this frame's update.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func checkItemPickup(_ client: Int, oldInventory: [Int32]) throws(EngineError) {}

    /// Refreshes a bot's inventory from its player state (`BotUpdateInventory`).
    ///
    /// Armour, weapons, ammunition, health, the holdable item, powerups and flags are copied; the slots only Team
    /// Arena fills keep their values.
    ///
    /// ```swift
    /// try updateInventory(client)
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: Nothing in Quake III Arena; the signature matches the other bot AI calls.
    mutating func updateInventory(_ client: Int) throws(EngineError) {
        let oldInventory = bots.states[client].inventory
        let player = bots.states[client].currentPlayerState
        var inventory = oldInventory
        inventory[BotInventory.armour] = player.statistics[PlayerStatistic.armour.rawValue]
        let weapons = player.statistics[PlayerStatistic.weapons.rawValue]
        for (slot, weapon) in Self.inventoryWeapons {
            inventory[slot] = weapons & (1 << weapon.rawValue) != 0 ? 1 : 0
        }
        for (slot, weapon) in Self.inventoryAmmunition {
            inventory[slot] = player.ammunition[Int(weapon.rawValue)]
        }
        inventory[BotInventory.health] = player.statistics[PlayerStatistic.health.rawValue]
        let holdable = player.statistics[PlayerStatistic.holdableItem.rawValue]
        inventory[BotInventory.teleporter] = holdable == BotInventory.teleporterModel ? 1 : 0
        inventory[BotInventory.medkit] = holdable == BotInventory.medkitModel ? 1 : 0
        for (slot, powerup) in Self.inventoryPowerups {
            inventory[slot] = player.powerups[powerup.rawValue] != 0 ? 1 : 0
        }
        bots.states[client].inventory = inventory
        try checkItemPickup(client, oldInventory: oldInventory)
    }

    /// Puts where a bot's enemy is into the bot's inventory, for the fuzzy weights (`BotUpdateBattleInventory`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - enemy: The enemy's entity number.
    /// - Throws: `EngineError` when the library fails.
    mutating func updateBattleInventory(_ client: Int, enemy: Int) throws(EngineError) {
        let information = try botEntityInformation(enemy)
        var direction = information.origin - bots.states[client].origin
        bots.states[client].inventory[BotInventory.enemyHeight] = Int32(truncating: direction.z)
        direction.z = 0
        bots.states[client].inventory[BotInventory.enemyHorizontalDistance] = Int32(truncating: direction.length)
    }

    /// Uses a bot's holdable item when its health is low (`BotBattleUseItems`).
    ///
    /// Below 40 health a bot without a flag uses its teleporter; below 60 it uses its medkit. Both checks run, so a
    /// bot holding either uses it once each.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func battleUseItems(_ client: Int) throws(EngineError) {
        let inventory = bots.states[client].inventory
        if inventory[BotInventory.health] < 40, inventory[BotInventory.teleporter] > 0 {
            if try !isCarryingCTFFlag(client) { try botUse(client) }
        }
        if inventory[BotInventory.health] < 60, inventory[BotInventory.medkit] > 0 {
            try botUse(client)
        }
    }
}
