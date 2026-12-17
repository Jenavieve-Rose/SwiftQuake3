// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotAggression`, `BotFeelingBad`, `BotWantsToRetreat`, `BotWantsToChase`,
// `BotWantsToHelp`, `BotCanAndWantsToRocketJump`, `BotHasPersistantPowerupAndWeapon`)

import Quake3Foundation

// MARK: - 14.9b: feelings

extension NativeGame {
    /// The weapons that give a bot aggression, best first.
    ///
    /// Each entry is a weapon's inventory slot, its ammunition's slot, the least ammunition that counts, and the
    /// aggression the weapon gives, in `BotAggression`'s order.
    static let aggressionWeapons: [(weapon: Int, ammunition: Int, least: Int32, aggression: Float)] = [
        (BotInventory.bfg, BotInventory.bfgAmmunition, 7, 100),
        (BotInventory.railgun, BotInventory.slugs, 5, 95),
        (BotInventory.lightningGun, BotInventory.lightningAmmunition, 50, 90),
        (BotInventory.rocketLauncher, BotInventory.rockets, 5, 90),
        (BotInventory.plasmaGun, BotInventory.cells, 40, 85),
        (BotInventory.grenadeLauncher, BotInventory.grenades, 10, 80),
        (BotInventory.shotgun, BotInventory.shells, 10, 50),
    ]

    /// The weapons good enough to fight with a persistent powerup.
    ///
    /// Each entry is a weapon's inventory slot, its ammunition's slot and the least ammunition that counts, in
    /// `BotHasPersistantPowerupAndWeapon`'s order. Team Arena's weapons stay in, as id's game reads them too.
    static let persistentPowerupWeapons: [(weapon: Int, ammunition: Int, least: Int32)] = [
        (BotInventory.bfg, BotInventory.bfgAmmunition, 7),
        (BotInventory.railgun, BotInventory.slugs, 5),
        (BotInventory.lightningGun, BotInventory.lightningAmmunition, 50),
        (BotInventory.rocketLauncher, BotInventory.rockets, 5),
        (BotInventory.nailGun, BotInventory.nails, 5),
        (BotInventory.proximityLauncher, BotInventory.mines, 5),
        (BotInventory.chainGun, BotInventory.belt, 40),
        (BotInventory.plasmaGun, BotInventory.cells, 20),
    ]

    /// Returns how ready a bot is to fight, from 0 to 100 (`BotAggression`).
    ///
    /// Quad damage gives 70 unless the bot holds the gauntlet away from its enemy. A much higher enemy, health
    /// below 60, or health below 80 with armour below 40 give 0. Otherwise the best weapon with enough ammunition
    /// decides, from 100 for the BFG10K down to 50 for the shotgun, and 0 without one.
    ///
    /// ```swift
    /// if try aggression(client) < 50 { return true }
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The aggression.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func aggression(_ client: Int) throws(EngineError) -> Float {
        let state = bots.states[client]
        let inventory = state.inventory
        if inventory[BotInventory.quad] != 0 {
            if state.weapon != Weapon.gauntlet.rawValue || inventory[BotInventory.enemyHorizontalDistance] < 80 {
                return 70
            }
        }
        if inventory[BotInventory.enemyHeight] > 200 { return 0 }
        if !Self.isHealthy(inventory) { return 0 }
        for entry in Self.aggressionWeapons
        where inventory[entry.weapon] > 0 && inventory[entry.ammunition] > entry.least {
            return entry.aggression
        }
        return 0
    }

    /// Returns how badly a bot feels, from 0 to 100, by its weapon and health (`BotFeelingBad`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: 100 with the gauntlet or below 40 health, 90 with the machine gun, 80 below 60 health, otherwise 0.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func feelingBad(_ client: Int) throws(EngineError) -> Float {
        let state = bots.states[client]
        if state.weapon == Weapon.gauntlet.rawValue { return 100 }
        if state.inventory[BotInventory.health] < 40 { return 100 }
        if state.weapon == Weapon.machineGun.rawValue { return 90 }
        if state.inventory[BotInventory.health] < 60 { return 80 }
        return 0
    }

    /// Returns `true` if a bot would rather not fight; otherwise, `false` (`BotWantsToRetreat`).
    ///
    /// A flag carrier always retreats; a bot never retreats from an enemy with a flag; a bot going for the enemy
    /// flag retreats, and so does one with too little aggression.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot retreats; otherwise, `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func wantsToRetreat(_ client: Int) throws(EngineError) -> Bool {
        if bots.gameType == GameType.captureTheFlag.rawValue, try isCarryingCTFFlag(client) { return true }
        let enemy = bots.states[client].enemy
        if enemy >= 0 {
            let information = try botEntityInformation(enemy)
            if try entityCarriesFlag(information) { return false }
        }
        if bots.states[client].team.longTermGoal == .getFlag { return true }
        return try aggression(client) < 50
    }

    /// Returns `true` if a bot chases its enemy when it loses sight of it; otherwise, `false` (`BotWantsToChase`).
    ///
    /// In capture the flag a flag carrier never chases and every bot chases an enemy with a flag; a bot going for
    /// the enemy flag doesn't chase; otherwise a bot chases with enough aggression.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot chases; otherwise, `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func wantsToChase(_ client: Int) throws(EngineError) -> Bool {
        if bots.gameType == GameType.captureTheFlag.rawValue {
            if try isCarryingCTFFlag(client) { return false }
            let information = try botEntityInformation(bots.states[client].enemy)
            if try entityCarriesFlag(information) { return true }
        }
        if bots.states[client].team.longTermGoal == .getFlag { return false }
        return try aggression(client) > 50
    }

    /// Returns `true`: a bot always wants to help a teammate (`BotWantsToHelp`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func wantsToHelp(_ client: Int) throws(EngineError) -> Bool {
        true
    }

    /// Returns `true` if a bot may and wants to rocket jump; otherwise, `false` (`BotCanAndWantsToRocketJump`).
    ///
    /// The bot needs `bot_rocketjump`, the rocket launcher with at least 3 rockets, no quad damage, at least 60
    /// health and either 90 health or 40 armour, and a weapon-jumping characteristic of at least 0.5.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot rocket jumps; otherwise, `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func canAndWantsToRocketJump(_ client: Int) throws(EngineError) -> Bool {
        guard bots.variables.rocketJump.integer != 0 else { return false }
        let inventory = bots.states[client].inventory
        if inventory[BotInventory.rocketLauncher] <= 0 { return false }
        if inventory[BotInventory.rockets] < 3 { return false }
        if inventory[BotInventory.quad] != 0 { return false }
        if inventory[BotInventory.health] < 60 { return false }
        if inventory[BotInventory.health] < 90, inventory[BotInventory.armour] < 40 { return false }
        let jumper = try boundedCharacteristicFloat(
            bots.states[client].character, .weaponJumping, minimum: 0, maximum: 1)
        return jumper >= 0.5
    }

    /// Returns `true` if a bot is healthy and armed well enough to fight with a persistent powerup; otherwise,
    /// `false` (`BotHasPersistantPowerupAndWeapon`).
    ///
    /// Quake III Arena's game skips Team Arena's check for the powerup itself, so only health and weapons count.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when the bot is healthy and has a good weapon with ammunition; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func hasPersistentPowerupAndWeapon(_ client: Int) throws(EngineError) -> Bool {
        let inventory = bots.states[client].inventory
        guard Self.isHealthy(inventory) else { return false }
        return Self.persistentPowerupWeapons.contains {
            inventory[$0.weapon] > 0 && inventory[$0.ammunition] > $0.least
        }
    }

    /// Returns `true` if a bot has at least 60 health, and 40 armour while below 80 health; otherwise, `false`.
    ///
    /// - Parameter inventory: The bot's inventory.
    /// - Returns: `true` when the bot is healthy enough to fight; otherwise, `false`.
    private static func isHealthy(_ inventory: [Int32]) -> Bool {
        if inventory[BotInventory.health] < 60 { return false }
        if inventory[BotInventory.health] < 80, inventory[BotInventory.armour] < 40 { return false }
        return true
    }
}
