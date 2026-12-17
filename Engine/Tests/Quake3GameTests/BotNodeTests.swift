// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Testing

@testable import Quake3Game

/// Checks the pure parts of the bots' node machine, chunk 14.9d.
///
/// The parts are from `ai_dmnet.c`: the weapons a bot shoots buttons and mines with, the steps along a patrol,
/// and moving a team goal onto a followed player. The nodes themselves need a game with bots and the bot library;
/// T14.8's scenarios compare them with the bytecode's.
@Suite("Bot node machine")
struct BotNodeTests {
    /// Returns an inventory holding the given slots, one of each.
    ///
    /// - Parameter slots: The `INVENTORY_*` slots to fill.
    /// - Returns: The inventory, ``BotState/inventoryCount`` slots long.
    static func inventory(_ slots: Int...) -> [Int32] {
        var inventory = [Int32](repeating: 0, count: BotState.inventoryCount)
        for slot in slots { inventory[slot] = 1 }
        return inventory
    }

    @Test("A bot shoots buttons with its first loaded weapon, machine gun first, and with nothing loaded has none")
    func activateWeapon() {
        let weapons = NativeGame.activateWeapons
        #expect(NativeGame.firstLoadedWeapon(in: Self.inventory(), of: weapons) == nil)
        let both = Self.inventory(
            BotInventory.machineGun, BotInventory.bullets, BotInventory.railgun, BotInventory.slugs)
        #expect(NativeGame.firstLoadedWeapon(in: both, of: weapons) == Weapon.machineGun.rawValue)
        let empty = Self.inventory(BotInventory.machineGun, BotInventory.railgun, BotInventory.slugs)
        #expect(NativeGame.firstLoadedWeapon(in: empty, of: weapons) == Weapon.railgun.rawValue)
        let bfg = Self.inventory(BotInventory.bfg, BotInventory.bfgAmmunition)
        #expect(NativeGame.firstLoadedWeapon(in: bfg, of: weapons) == Weapon.bfg.rawValue)
    }

    @Test("A bot shoots mines with a plasma gun, a rocket launcher or the BFG, in that order")
    func mineClearingWeapon() {
        let weapons = NativeGame.mineClearingWeapons
        let machineGun = Self.inventory(BotInventory.machineGun, BotInventory.bullets)
        #expect(NativeGame.firstLoadedWeapon(in: machineGun, of: weapons) == nil)
        let rockets = Self.inventory(
            BotInventory.rocketLauncher, BotInventory.rockets, BotInventory.bfg, BotInventory.bfgAmmunition)
        #expect(NativeGame.firstLoadedWeapon(in: rockets, of: weapons) == Weapon.rocketLauncher.rawValue)
        let plasma = Self.inventory(BotInventory.plasmaGun, BotInventory.cells, BotInventory.rocketLauncher)
        #expect(NativeGame.firstLoadedWeapon(in: plasma, of: weapons) == Weapon.plasmaGun.rawValue)
    }

    @Test("A patrol walks one way, turns round at either end, and ends with a single point")
    func patrolSteps() {
        #expect(NativeGame.patrolStep(from: 0, count: 3, flags: []) == (1, []))
        #expect(NativeGame.patrolStep(from: 2, count: 3, flags: []) == (1, [.back]))
        #expect(NativeGame.patrolStep(from: 1, count: 3, flags: [.back]) == (0, [.back]))
        #expect(NativeGame.patrolStep(from: 0, count: 3, flags: [.back]) == (1, []))
        #expect(NativeGame.patrolStep(from: 0, count: 1, flags: []) == (nil, [.back]))
        #expect(NativeGame.patrolStep(from: 0, count: 1, flags: [.back, .loop]) == (nil, [.loop]))
    }

    @Test("Following a player moves a goal's entity, area, origin and box, and keeps its number, flags and item")
    func followingGoal() {
        var goal = BotGoal()
        goal.number = 7
        goal.flags = .item
        goal.itemInfo = 3
        let moved = goal.following(entity: 2, area: 40, origin: Vector3(1, 2, 3))
        #expect(moved.entity == 2 && moved.area == 40 && moved.origin == Vector3(1, 2, 3))
        #expect(moved.mins == Vector3(-8, -8, -8) && moved.maxs == Vector3(8, 8, 8))
        #expect(moved.number == 7 && moved.flags == .item && moved.itemInfo == 3)
    }
}
