// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module runs retail maps' items, movers, triggers and targets as the retail bytecode
/// does (T7.9 for step 7.7e, design doc D-5).
@Suite("Native game module maps")
struct NativeMapTests {
    /// The maps played: between them they hold every spawn function of the retail maps outside the team games.
    ///
    /// - `q3dm0`: doors, a rotating part, a portal, teleporters, delays and timers.
    /// - `q3dm7`: doors, buttons and a portal camera.
    /// - `q3dm11`: buttons, a shooter, a printed message, relays, hurting triggers and jump pads.
    /// - `q3dm15`: a pendulum, hurting triggers and teleporters.
    /// - `q3dm19`: bobbing parts, flight and removed powerups.
    /// - `q3tourney6`: bobbing parts, a button, a trigger that always fires, and the BFG.
    static let maps = ["q3dm0", "q3dm7", "q3dm11", "q3dm15", "q3dm19", "q3tourney6"]

    @Test(
        "A map runs alone, then with a player touring its items and triggers, as with the bytecode",
        .tags(.retailData), .enabled(if: RetailData.isAvailable), arguments: maps)
    func mapMatchesBytecode(_ map: String) async throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let bytes = try #require(try files.contents(of: "maps/\(map).bsp"))
        let steps = Self.script(map: map, places: Self.places(in: try BSPFile(contents: bytes, file: map)))
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.hasPrefix("Item: 0 ") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the places the player visits: each item's origin, and the middle of each trigger, door and button,
    /// in the map's order, at most 40.
    ///
    /// - Parameter map: The map.
    /// - Returns: The places, in world units.
    static func places(in map: BSPFile) -> [Vector3] {
        var places: [Vector3] = []
        for entity in map.entities {
            let classname = entity["classname"] ?? ""
            let isPart = ["trigger_", "func_door", "func_button", "func_plat"].contains { classname.hasPrefix($0) }
            if isPart, let model = entity["model"], model.hasPrefix("*"), let index = Int(model.dropFirst()),
                map.models.indices.contains(index)
            {
                let bounds = map.models[index].bounds
                places.append((bounds.minimum + bounds.maximum) * 0.5)
            } else if ["item_", "weapon_", "ammo_", "holdable_"].contains(where: { classname.hasPrefix($0) }),
                let origin = entity["origin"]
            {
                let parts = origin.split(separator: " ").compactMap { Float($0) }
                if parts.count == 3 { places.append(Vector3(parts[0], parts[1], parts[2])) }
            }
        }
        return Array(places.prefix(40))
    }

    /// Returns the script: the map runs alone long enough for its items to land and its movers and timers to
    /// start, then one player joins and moves at random, holding every button, so that it walks, jumps, fires
    /// and uses what it picks up; with cheats on, it then goes to each place in turn and moves about there.
    ///
    /// - Parameters:
    ///   - map: The map's name.
    ///   - places: Where the player goes, by `setviewpos`.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func script(map: String, places: [Vector3]) -> [String] {
        var steps = [
            "force\tbot_enable\t0", "force\tdedicated\t1", "force\tsv_pure\t0", "force\tg_doWarmup\t0",
            "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tg_debugDamage\t1", "serverinit",
            "frametime\t5000", "spawn\t\(map)",
            "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t", "force\tsv_cheats\t0",
        ]
        var time = 318
        var seed = 900
        // Adds frames; with `player` the player sends three moves before each.
        func frames(_ count: Int, player: Bool) {
            for _ in 0..<count {
                if player {
                    steps.append("playersend\t0\t3\t1\t\(time)\t16\t\(seed)")
                    seed += 1
                }
                steps.append("serverframe\t0\t50\t0")
                time += 50
            }
        }
        frames(60, player: false)
        steps += [
            "playerconnect\t0\t1001\t\\\\name\\\\Alice\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\sarge\\\\handicap\\\\100",
            "playerbuttons\t0\t-1", "playersend\t0\t0\t0\t0\t0\t0", "playerfragments\t0\t0",
            "playersend\t0\t1\t0\t\(time)\t16\t1",
        ]
        frames(100, player: true)
        steps.append("force\tsv_cheats\t1")
        frames(10, player: true)
        for (index, place) in places.enumerated() {
            let position = "\(Int(place.x)) \(Int(place.y)) \(Int(place.z)) \(index * 37 % 360)"
            steps.append("playercommand\t0\tsetviewpos \(position)")
            frames(8, player: true)
        }
        return steps
    }
}
