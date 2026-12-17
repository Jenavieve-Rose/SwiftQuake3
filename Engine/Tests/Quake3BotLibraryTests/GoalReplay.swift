// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The port's whole bot library, its goals, movement and weapons, run by the steps of a capture and written as the
/// rows `Reference/id/bots_goals.c` writes for id's (`be_interface.c`, `be_ai_goal.c`, `be_ai_move.c`,
/// `be_ai_weap.c`, `be_ea.c`).
///
/// The library is set up, given maps and frames, and asked exactly as the capture's verbs ask id's, through the
/// world of ``CollisionBotImport``. The level items' rows are made in `GoalReplay+Items.swift`, the walks in
/// `GoalReplay+Movement.swift` and the weapons' in `GoalReplay+Weapons.swift`. What the library prints becomes a
/// `print` row before the next row and at the end of each step, as the harness's `FlushPrints` does.
///
/// ```swift
/// var replay = GoalReplay(files: files)
/// for step in trace.steps where step.verb != "mount" { #expect(try replay.run(step) == step.rows) }
/// ```
struct GoalReplay {
    /// The library under test.
    var library: BotLibrary

    /// The world the library traces, prints and reads entities in.
    let engine = CollisionBotImport()

    /// Where maps are read from, for `loadmap` and `botmap`.
    let assets: GameAssets

    /// The rows of the step being run.
    var rows: [[String]] = []

    /// The draws of the step being run, seeded by its seed field (`Q_rand`, as the harness's `Choice`).
    var draws = AASDraws(seed: 0)

    /// The counts an inventory's slots are drawn below, one picked at random for each slot (`DrawInventory`).
    static let inventoryLimits = [1, 4, 250, 1000]

    /// Creates a replay whose library reads from some game files.
    ///
    /// - Parameter files: The game files.
    init(files: GameFileSystem) {
        library = BotLibrary(files: files)
        assets = GameAssets(files: files)
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    /// - Throws: The decoder's, file system's or library's error.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        rows = []
        switch step.verb {
        case "botrandom": library.random = WindowsRandom(seed: UInt32(step.field(0)) ?? 0)
        case "botvar": library.setVariable(step.field(0), to: step.field(1))
        case "botsetup": write("setup", String(try library.setUp(world: engine).rawValue))
        case "loadmap": try loadMap(step.field(0))
        case "botmap":
            let checksum = try CollisionMap(try assets.map(at: "maps/\(step.field(0)).bsp")).checksum
            library.setVariable("sv_mapChecksum", to: String(Int32(bitPattern: checksum)))
            write("loadmap", String(try library.loadMap(step.field(0), world: engine).rawValue))
        case "botframe":
            let time = IntelligenceReplay.float(step.field(0))
            write("frame", String(try library.startFrame(time: time, world: engine).rawValue))
        case "botshutdown": write("shutdown", String(try library.shutDown(world: engine).rawValue))
        default:
            if !runStateStep(step) && !runItemStep(step) && !runWeaponStep(step) {
                try runMovementStep(step)
            }
        }
        flush()
        return rows
    }

    /// Loads a map's collision model into the world and writes its `map` row, as collision.c's `loadmap` does.
    ///
    /// - Parameter path: The map's path in the game files.
    /// - Throws: The decoder's or file system's error.
    private mutating func loadMap(_ path: String) throws {
        let file = try assets.map(at: path)
        let map = try CollisionMap(file)
        engine.map = map
        engine.entityText = String(gameBytes: Array(file.entityText.prefix { $0 != 0 }))
        let sizes = [map.modelCount, map.clusterCount, map.areaCount, map.leafs.count, map.patches.count]
        write(["map", map.checksum.eightHexadecimalDigits] + sizes.map(String.init))
    }

    /// Runs a step that makes a state or loads its weights.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb makes or fills a state; otherwise, `false`.
    private mutating func runStateStep(_ step: ReferenceTrace.Step) -> Bool {
        let handle = IntelligenceReplay.integer(step.field(0))
        switch step.verb {
        case "goalstate": write("goalstate", String(library.allocateGoalState(client: handle)))
        case "itemweights":
            let status = library.loadItemWeights(handle, file: step.field(1), world: engine)
            write("itemweights", String(status.rawValue))
        case "movestate": write("movestate", String(library.allocateMoveState()))
        case "weaponstate": write("weaponstate", String(library.allocateWeaponState()))
        case "weaponweights":
            let status = library.loadWeaponWeights(handle, file: step.field(1), world: engine)
            write("weaponweights", String(status.rawValue))
        default: return false
        }
        return true
    }

    /// Returns an inventory drawn as the harness's `DrawInventory` draws one: each of 256 counts below a limit
    /// drawn from ``inventoryLimits``.
    ///
    /// - Returns: The inventory.
    mutating func drawInventory() -> [Int32] {
        (0..<256).map { _ in Int32(draws.choice(Self.inventoryLimits[draws.choice(4)])) }
    }

    /// Writes a goal as the harness's `WriteGoal` does: a result, then every field of id's `bot_goal_t`.
    ///
    /// - Parameters:
    ///   - label: The row's first field.
    ///   - result: The number the call that gave the goal returned.
    ///   - goal: The goal, zero where the call left the game's copy alone.
    mutating func write(_ label: String, result: Int32, goal: BotGoal) {
        write(
            label, String(result), goal.origin.spacedBits, String(goal.area), goal.mins.spacedBits,
            goal.maxs.spacedBits, String(goal.entity), String(goal.number), String(goal.flags.rawValue),
            String(goal.itemInfo))
    }

    /// Writes a row after what was printed so far.
    ///
    /// - Parameter fields: The row's fields.
    mutating func write(_ fields: String...) { write(fields) }

    /// Writes a row after what was printed so far.
    ///
    /// - Parameter fields: The row's fields.
    mutating func write(_ fields: [String]) {
        flush()
        rows.append(fields)
    }

    /// Writes what the library printed since the last row as a `print` row with id's prefixes, if it printed
    /// anything (`FlushPrints`).
    mutating func flush() {
        let printed = engine.takePrinted()
        if !printed.isEmpty { rows.append(["print", printed]) }
    }
}
