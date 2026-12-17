// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// The whole library on retail data: setup, a map's load, frames until its routing is ready, the AI's states,
/// and shutdown (`be_interface.c`, `be_ai_goal.c`, `be_ai_move.c`, `be_ai_weap.c`).
///
/// What each part computes is compared with id's in its own trace tests; this suite proves the parts work
/// together in id's order, as the server's bridge and the native game reach them.
@Suite("Bot library on retail data")
struct BotLibrarySetupTests {
    /// Returns a library set up on the retail archives, with `q3dm1` loaded and its routing ready.
    ///
    /// - Parameters:
    ///   - workspace: The folder whose `data` links the retail archives.
    ///   - engine: The world, which gets the map's collision model and entities.
    /// - Returns: The library.
    /// - Throws: An error when the files or the map can't be read.
    static func loadedLibrary(in workspace: TemporaryWorkspace, engine: CollisionBotImport) throws -> BotLibrary {
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let file = try GameAssets(files: files).map(at: "maps/q3dm1.bsp")
        engine.map = try CollisionMap(file)
        engine.entityText = String(gameBytes: Array(file.entityText.prefix { $0 != 0 }))
        var library = BotLibrary(files: files)
        let checksum = String(Int32(bitPattern: try CollisionMap(file).checksum))
        for (name, value) in [
            ("maxclients", "64"), ("maxentities", "1024"), ("g_gametype", "0"), ("sv_mapChecksum", checksum),
        ] {
            library.setVariable(name, to: value)
        }
        #expect(try library.setUp(world: engine) == .noError)
        #expect(try library.loadMap("q3dm1", world: engine) == .noError)
        var time: Float = 0
        while !library.isNavigationInitialized && time < 60 {
            time += 0.1
            #expect(try library.startFrame(time: time, world: engine) == .noError)
        }
        return library
    }

    @Test(
        "Setup, a retail map and shutdown run in id's order", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func setUpAndShutDown() throws {
        let workspace = try TemporaryWorkspace()
        let engine = CollisionBotImport()
        var library = try Self.loadedLibrary(in: workspace, engine: engine)
        let printed = engine.takePrinted()
        #expect(library.isSetUp && library.isNavigationInitialized)
        #expect(printed.contains("loaded weapons.c") && printed.contains("loaded items.c"))
        #expect(printed.contains("------------ Map Loading ------------"))
        #expect(!printed.contains("Error") && !printed.contains("Fatal"), "\(printed)")
        let status = try library.shutDown(world: engine)
        #expect(status == .noError)
        #expect(!library.isSetUp && !library.isNavigationInitialized)
    }

    @Test(
        "A bot with retail weights finds level items, moves between them and picks a weapon", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func botStates() throws {
        let workspace = try TemporaryWorkspace()
        let engine = CollisionBotImport()
        var library = try Self.loadedLibrary(in: workspace, engine: engine)
        _ = engine.takePrinted()
        let goals = library.allocateGoalState(client: 0)
        let moves = library.allocateMoveState()
        let weapons = library.allocateWeaponState()
        #expect(goals != 0 && moves != 0 && weapons != 0)
        #expect(library.loadItemWeights(goals, file: "bots/sarge_i.c", world: engine) == .noError)
        #expect(library.loadWeaponWeights(weapons, file: "bots/sarge_w.c", world: engine) == .noError)
        // Level items are numbered from 1 in the order the map lists them; a name finds the first with it.
        let names = (1...64).compactMap { library.goalName($0) }.filter { !$0.isEmpty }
        #expect(names.count > 10)
        var start = BotGoal()
        var target = BotGoal()
        #expect(library.levelItemGoal(after: -1, named: try #require(names.first), into: &start) >= 0)
        #expect(library.levelItemGoal(after: -1, named: try #require(names.last), into: &target) >= 0)
        #expect(start.area != 0 && target.area != 0 && start.area != target.area)
        var initial = BotInitialMove()
        initial.origin = start.origin
        initial.thinkTime = 0.1
        initial.presence = AASPresence.normal.rawValue
        initial.viewOffset = Vector3(0, 0, 26)
        initial.addedFlags = .onGround
        library.initializeMoveState(moves, initial, world: engine)
        let result = library.moveToGoal(moves, goal: target, travelFlags: .default, world: engine)
        #expect(!result.isFailure && result.travelType != 0, "\(result)")
        var view = Vector3.zero
        #expect(
            library.movementViewTarget(
                moves, goal: target, travelFlags: .default, lookAhead: 300, target: &view, world: engine))
        var inventory = [Int32](repeating: 0, count: GameInventory.count)
        inventory[GameInventory.rocketLauncher] = 1
        inventory[GameInventory.rockets] = 10
        #expect(library.chooseBestFightWeapon(weapons, inventory: inventory, world: engine) == 5)
        let information = try #require(library.weaponInformation(weapons, weapon: 5, world: engine))
        #expect(information.name == "Rocket Launcher" && information.projectile.name == "rocket")
        #expect(!engine.takePrinted().contains("Error"))
    }
}

/// The inventory slots these tests fill (`inv.h`, `botfiles/inv.h`).
enum GameInventory {
    /// The number of slots the game passes (`MAX_ITEMS`).
    static let count = 256

    /// The rocket launcher's slot (`INVENTORY_ROCKETLAUNCHER`).
    static let rocketLauncher = 8

    /// The rockets' slot (`INVENTORY_ROCKETS`).
    static let rockets = 23
}
