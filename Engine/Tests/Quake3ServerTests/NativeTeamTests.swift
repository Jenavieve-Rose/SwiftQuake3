// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module plays the team games and the single-player podium as the retail bytecode
/// does (T7.9 for step 7.7f, design doc D-5).
///
/// One player plays, so the bonuses for fragging another player wait for a second (ledger L-3).
@Suite("Native game module team games")
struct NativeTeamTests {
    /// The capture-the-flag maps.
    static let flagMaps = ["q3ctf1", "q3ctf2", "q3ctf3", "q3ctf4"]

    @Test(
        "A player joins a team deathmatch, chats with its location, calls a leader vote and changes team",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func teamDeathmatchMatchesBytecode() async throws {
        var script = ComparisonScript(map: "q3dm7", gameType: 3, settings: ["g_teamAutoJoin\t1"])
        script.connect()
        script.frames(40, player: true)
        for text in ["say_team hello", "callteamvote leader", "teamvote yes", "callteamvote leader Bob"] {
            script.command(text)
        }
        script.frames(20, player: true)
        for text in ["team red", "say_team here", "callteamvote leader 0", "teamvote no", "team b", "kill"] {
            script.command(text)
            script.frames(30, player: true)
        }
        script.frames(700, player: true)
        let bytecode = try await PlayerComparison.play(.interpreted, steps: script.steps)
        let native = try await PlayerComparison.play(.native, steps: script.steps)
        #expect(bytecode.contains { $0.contains { $0.contains("tinfo ") } })
        #expect(bytecode.contains { $0.contains { $0.contains("is the new team leader") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    @Test(
        "A player takes, captures, returns and drops the flag in capture the flag",
        .tags(.retailData), .enabled(if: RetailData.isAvailable), arguments: flagMaps)
    func captureTheFlagMatchesBytecode(_ map: String) async throws {
        let script = try Self.flagScript(on: map)
        let bytecode = try await PlayerComparison.play(.interpreted, steps: script.steps)
        let native = try await PlayerComparison.play(.native, steps: script.steps)
        for text in ["got the BLUE flag", "captured the BLUE flag", "The BLUE flag has returned"] {
            #expect(bytecode.contains { $0.contains { $0.contains(text) } }, "\(text)")
        }
        // After the death by rockets the flag comes back. On q3ctf4 its carrier falls into a void that hurts, so it
        // returns at once with a message; elsewhere it lies dropped (status 2) and its timeout resets it silently.
        let returns = bytecode.filter { row in
            row.first == "line" && row.contains { $0.contains("broadcast: print \"The BLUE") }
        }
        let statuses = bytecode.filter { $0.first == "configstring" && $0.dropFirst().first == "23" }.compactMap(\.last)
        let dropped = statuses.firstIndex(of: "02").map { statuses[$0...].contains("00") } ?? false
        #expect(returns.count == 2 || dropped)
        PlayerComparison.expectEqual(bytecode, native)
    }

    @Test(
        "A player that stops answering is dropped in the middle of the game's frame, as with the bytecode",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func dropInGameFrameMatchesBytecode() async throws {
        // The game sends the team overlay every second during its frame (`CheckTeamStatus`) to a player on a team
        // that asked for it. The player acknowledges none, so its reliable commands overflow, and the server drops it
        // there: the game's `ClientDisconnect` runs while the game is still in its frame (audit A7.3).
        var script = ComparisonScript(map: "q3dm7", gameType: 3, settings: ["g_teamAutoJoin\t1"])
        script.connect(wantsTeamOverlay: true)
        script.frames(40, player: true)
        script.frames(1400, player: false)
        let bytecode = try await PlayerComparison.play(.interpreted, steps: script.steps)
        let native = try await PlayerComparison.play(.native, steps: script.steps)
        #expect(bytecode.contains { $0.contains { $0.contains("Server command overflow") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    @Test(
        "Two players on opposing teams frag each other around the flags as with the bytecode",
        .disabled("Needs Phase 15: a second human player connects from the network, with a challenge (15.2)"),
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func twoTeamsMatchBytecode() async throws {
        // Alice takes the blue flag; Bob, beside her and facing her, fires the railgun until she dies, which gives
        // him the bonuses for fragging a carrier and defending his flag (`Team_FragBonuses`, ledger L-3).
        let (_, blue) = try Self.flags(on: "q3ctf1")
        var script = ComparisonScript(map: "q3ctf1", gameType: 4, settings: [])
        script.connect()
        script.connect(1, name: "Bob", model: "visor")
        script.frames(10)
        script.command("team red")
        script.command("team blue", by: 1)
        script.frames(20)
        script.steps.append("force\tsv_cheats\t1")
        script.frames(2)
        script.steps.append("playerangles\t1\t0\t0\t0")
        for number in [0, 1] { script.command("give all", by: number) }
        script.command("setviewpos \(Int(blue.x)) \(Int(blue.y)) \(Int(blue.z)) 0")
        script.command("setviewpos \(Int(blue.x) + 96) \(Int(blue.y)) \(Int(blue.z)) 180", by: 1)
        script.steps += ["playerbuttons\t1\t1", "playerweapon\t1\t7"]
        script.frames(200)
        script.steps += ["playerbuttons\t1\t-5", "playerangles\t1", "playerweapon\t1\t-1"]
        script.frames(600)
        let bytecode = try await PlayerComparison.play(.interpreted, steps: script.steps)
        let native = try await PlayerComparison.play(.native, steps: script.steps)
        #expect(bytecode.contains { $0.contains { $0.contains("MOD_RAILGUN") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    @Test(
        "A single-player game reaches its time limit and puts the player on the podium",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func singlePlayerPodiumMatchesBytecode() async throws {
        var script = ComparisonScript(map: "q3dm1", gameType: 2, settings: ["timelimit\t1"])
        script.connect()
        script.frames(20, player: true)
        script.frames(1220, player: false)
        script.frames(60, player: true)
        script.steps.append("gamecommand\t0\tabort_podium")
        script.frames(40, player: true)
        let bytecode = try await PlayerComparison.play(.interpreted, steps: script.steps)
        let native = try await PlayerComparison.play(.native, steps: script.steps)
        #expect(bytecode.contains { $0.contains { $0.contains("models/mapobjects/podium") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the capture-the-flag script for a map: Alice joins red, takes the blue flag, captures it, takes it
    /// and kills herself, then takes it and dies to her own rockets, and the flag comes back.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The script.
    /// - Throws: An error when the map can't be read or has no flags.
    static func flagScript(on map: String) throws -> ComparisonScript {
        let (red, blue) = try flags(on: map)
        var script = ComparisonScript(map: map, gameType: 4, settings: [])
        script.connect()
        script.frames(10, player: true)
        for text in ["team red", "say_team hello"] {
            script.command(text)
            script.frames(20, player: true)
        }
        script.steps.append("force\tsv_cheats\t1")
        // The game reads `sv_cheats` into `g_cheats` at its next frame.
        script.frames(2, player: true)
        // Takes the blue flag, captures it, takes it again and gives it back by killing itself.
        for (place, frames) in [(blue, 10), (red, 10), (blue, 10)] {
            script.command("setviewpos \(Int(place.x)) \(Int(place.y)) \(Int(place.z)) 0")
            script.frames(frames, player: true)
        }
        script.command("kill")
        script.frames(60, player: true)
        // Takes it again and dies to its own rockets, which drops it; the flag lies there until it returns. The moves'
        // angles are fixed before `setviewpos` sets the view's offset from them, so that the later pitch looks down.
        script.steps.append("playerangles\t0\t0\t0\t0")
        script.command("setviewpos \(Int(blue.x)) \(Int(blue.y)) \(Int(blue.z)) 0")
        script.frames(10, player: true)
        script.steps += ["playerbuttons\t0\t1", "playerangles\t0\t16000\t0\t0", "playerweapon\t0\t5"]
        script.command("give rocket launcher")
        script.frames(200, player: true)
        script.steps += ["playerbuttons\t0\t-2", "playerangles\t0", "playerweapon\t0\t-1"]
        script.frames(700, player: true)
        return script
    }

    /// Returns where a capture-the-flag map's two flags stand.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The red flag's origin and the blue flag's.
    /// - Throws: An error when the map can't be read or lacks a flag.
    static func flags(on map: String) throws -> (red: Vector3, blue: Vector3) {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let bytes = try #require(try files.contents(of: "maps/\(map).bsp"))
        let file = try BSPFile(contents: bytes, file: map)
        let red = try #require(origin(of: "team_CTF_redflag", in: file))
        let blue = try #require(origin(of: "team_CTF_blueflag", in: file))
        return (red, blue)
    }

    /// Returns the origin of the first entity of a class in a map.
    ///
    /// - Parameters:
    ///   - classname: The class.
    ///   - map: The map.
    /// - Returns: The origin, or `nil` when the map has no such entity with an origin.
    static func origin(of classname: String, in map: BSPFile) -> Vector3? {
        guard let entity = map.entities.first(where: { $0["classname"] == classname }),
            let text = entity["origin"]
        else { return nil }
        let parts = text.split(separator: " ").compactMap { Float($0) }
        return parts.count == 3 ? Vector3(parts[0], parts[1], parts[2]) : nil
    }
}

extension ComparisonScript {
    /// Creates the start of a team test's script: the server set up for the game type on a retail map, which then
    /// runs for a second with no one on it.
    ///
    /// ```swift
    /// var script = ComparisonScript(map: "q3dm7", gameType: 3, settings: [])
    /// script.connect()
    /// ```
    ///
    /// - Parameters:
    ///   - map: The map's name.
    ///   - gameType: The `g_gametype`.
    ///   - settings: More variables, each a name and a value separated by a tab.
    init(map: String, gameType: Int, settings: [String]) {
        let opening =
            [
                "force\tbot_enable\t0", "force\tdedicated\t1", "force\tsv_pure\t0", "force\tg_doWarmup\t0",
                "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tg_debugDamage\t1",
                "force\tg_gametype\t\(gameType)",
            ] + settings.map { "force\t\($0)" } + [
                "serverinit", "frametime\t5000", "spawn\t\(map)", "force\tsv_referencedPaks\t",
                "force\tsv_referencedPakNames\t", "force\tsv_cheats\t0",
            ]
        self.init(steps: opening, seed: 900)
        frames(20, player: false)
    }
}
