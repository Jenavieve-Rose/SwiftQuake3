// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Scripted players in the room, against a server running either game module, for ``NativePlayerTests`` and
/// ``NativeCombatTests``.
///
/// Only one player is on the loopback until Phase 15 gives network players their challenges: id's server takes
/// a second loopback connection for the first one reconnecting. The room is the collision trace's map with four
/// spawn points and an intermission point written into its entities. The players are ``ScriptedPlayer``s on the
/// loopback, as in the client captures. ``script(playerCount:)`` covers what step 7.7c ports, with moves that
/// never press attack: connecting, spawning, moving, chat and voice, `team` and `follow`, scores, a vote that
/// passes and runs, the cheats, and a level shot's intermission.
///
/// ```swift
/// let rows = try await PlayerComparison.play(.native, steps: PlayerComparison.script(playerCount: 1))
/// ```
enum PlayerComparison {
    /// The entities written into the room after its world: spawn points and an intermission point.
    static let entities = """
        {
        "classname" "info_player_deathmatch"
        "origin" "-300 0 40"
        "angle" "90"
        }
        {
        "classname" "info_player_deathmatch"
        "origin" "400 0 40"
        "angle" "180"
        }
        {
        "classname" "info_player_deathmatch"
        "origin" "100 -450 40"
        }
        {
        "classname" "info_player_deathmatch"
        "origin" "-400 -100 40"
        "angle" "270"
        }
        {
        "classname" "info_player_intermission"
        "origin" "0 0 128"
        "angles" "30 45 0"
        }

        """

    /// The buttons the players' moves may hold: all but attack (1), so the commands meet a player that isn't
    /// fighting; ``NativeCombatTests`` fires.
    ///
    /// Use item (4) stays: a player holds nothing, which uses nothing, and in the intermission it says the player
    /// is ready, which ends the intermission.
    static let buttonMask: Int32 = ~1

    /// Returns the room's file with ``entities`` after its world.
    ///
    /// ```swift
    /// let bytes = try PlayerComparison.roomWithSpawnPoints(room)
    /// ```
    ///
    /// - Parameter room: The room's file.
    /// - Returns: The new file.
    /// - Throws: `MalformedDataError` when the room's directory has no entity lump inside the file.
    static func roomWithSpawnPoints(_ room: [UInt8]) throws -> [UInt8] { try adding(entities, to: room) }

    /// Returns a map's file with more entities after those it has.
    ///
    /// The new entity text goes at the end of the file, and the directory's first entry, the entity lump's offset
    /// and length, is pointed at it.
    ///
    /// - Parameters:
    ///   - text: The entities, as `{ "key" "value" }` blocks.
    ///   - room: The map's file.
    /// - Returns: The new file.
    /// - Throws: `MalformedDataError` when the map's directory has no entity lump inside the file.
    static func adding(_ text: String, to room: [UInt8]) throws -> [UInt8] {
        let offset = littleEndian(room, at: 8)
        let length = littleEndian(room, at: 12)
        guard room.count >= 16, offset >= 16, length > 0, offset + length <= room.count else {
            throw MalformedDataError(file: "room.bsp", offset: 8, reason: "The room has no entity lump")
        }
        let world = room[offset..<(offset + length)].prefix { $0 != 0 }
        let lump = Array(world) + Array(text.utf8) + [0]
        let directory = [room.count, lump.count].flatMap { value in
            (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        var bytes = room
        bytes.replaceSubrange(8..<16, with: directory)
        return bytes + lump
    }

    /// Returns the little-endian 32-bit number at a position in a file, or 0 past its end.
    ///
    /// - Parameters:
    ///   - bytes: The file.
    ///   - position: The number's first byte.
    /// - Returns: The number.
    static func littleEndian(_ bytes: [UInt8], at position: Int) -> Int {
        guard position + 4 <= bytes.count else { return 0 }
        return Int(Int32(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[position + $1]) << ($1 * 8) }))
    }

    /// Plays the script with each module and records the first row where they differ.
    ///
    /// - Parameter playerCount: How many players connect: 1, or 2 for a second one with its own commands.
    /// - Throws: `EngineError` when either server fails.
    static func compare(playerCount: Int) async throws {
        let steps = script(playerCount: playerCount)
        let bytecode = try await play(.interpreted, steps: steps)
        let native = try await play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("Vote passed.") } })
        #expect(bytecode.contains { $0.contains { $0.contains("entered the game") } })
        #expect(bytecode.last == ["console", "vstr nextmap\n"])
        expectEqual(bytecode, native)
    }

    /// Records an issue at the first row where the native module's rows differ from the bytecode's, and when
    /// their counts differ.
    ///
    /// - Parameters:
    ///   - bytecode: The bytecode's rows.
    ///   - native: The native module's rows.
    static func expectEqual(_ bytecode: [[String]], _ native: [[String]]) {
        for (index, row) in bytecode.enumerated() where index < native.count && native[index] != row {
            Issue.record("Row \(index): bytecode \(row), native \(native[index])")
            break
        }
        #expect(native.count == bytecode.count)
    }

    /// The commands the players send before the cheats are on, each with the player that sends it: chat and
    /// voice, scores, `team` and `follow`, votes, and mistakes.
    static let commands: [(player: Int, text: String)] = [
        (0, "say hello there"), (1, "say_team just me"), (1, "tell 0 psst"), (0, "tell 9 nobody"),
        (0, "vsay taunt"), (1, "vsay_team praise"), (1, "vtell 0 kill_insult"), (0, "vosay death_insult"),
        (0, "vtaunt"), (1, "score"), (0, "where"), (1, "god"), (0, "teamtask 3"), (1, "levelshot"),
        (0, "setviewpos 1 2 3 4"),
        (0, "nonsense words"), (0, "team"), (1, "follow alice"),
        (1, "follow"), (1, "follow 7"), (1, "follow 1"), (0, "gc 1 2"), (1, "gc 0 5"), (0, "gc 0 7"), (0, "gc 0 8"),
        (0, "callvote g_gametype 2"), (0, "callvote fraglimit 5;quit"), (1, "callvote map_restart"),
        (0, "callvote timelimit 9"), (0, "callvote fraglimit 7"), (1, "vote yes"), (0, "vote no"),
        (0, "callteamvote leader 1"), (1, "team free"), (1, "team red"),
    ]

    /// The commands the players send once the cheats are on, each with the player that sends it.
    static let cheatCommands: [(player: Int, text: String)] = [
        (0, "god"), (0, "notarget"), (0, "noclip"), (1, "give all"), (0, "give health"), (0, "give weapons"),
        (0, "give ammo"), (0, "give armor"), (0, "give excellent"), (0, "give nothing at all"), (0, "noclip"),
        (0, "setviewpos 1 2"), (0, "levelshot"), (1, "anything at all"), (0, "score"), (0, "vsay taunt"),
    ]

    /// The steps that start ``script(playerCount:)``: the server set up in the room, then Alice's connection.
    static let openingSteps = [
        "force\tbot_enable\t0", "force\tdedicated\t1", "force\tsv_pure\t0", "force\tg_doWarmup\t0",
        "force\tdmflags\t8", "force\tg_motd\tHello", "force\tsv_floodProtect\t0", "serverinit", "frametime\t5000",
        "spawn\troom",
        // The system info names the archive the bytecode came from, which the native module doesn't load, and
        // goes to the player again whenever one of its variables changes.
        "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t", "force\tsv_cheats\t0",
        "playerconnect\t0\t1001\t\\\\name\\\\Alice\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\sarge\\\\handicap\\\\100",
        "playerbuttons\t0\t\(buttonMask)", "playersend\t0\t0\t0\t0\t0\t0", "playerfragments\t0\t0",
        "playersend\t0\t1\t0\t300\t16\t1",
    ]

    /// Returns the script's steps, as a client capture writes them.
    ///
    /// Each command names the player that sends it; with one player, the second player's commands are the first
    /// one's.
    ///
    /// - Parameter playerCount: How many players connect: 1 or 2.
    /// - Returns: The steps.
    static func script(playerCount: Int) -> [String] {
        var steps = openingSteps
        var time = 318
        var seed = 100
        // Adds frames in which each of the players sends three moves.
        func frames(_ count: Int, players: [Int]) {
            for _ in 0..<count {
                for player in players {
                    steps.append("playersend\t\(player)\t3\t1\t\(time)\t16\t\(seed)")
                    seed += 1
                }
                steps.append("serverframe\t0\t50\t0")
                time += 50
            }
        }
        frames(10, players: [0])
        let players = Array(0..<playerCount)
        if playerCount > 1 {
            steps += [
                "playerconnect\t1\t1002\t\\\\name\\\\^1Bob\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\visor\\\\handicap\\\\100",
                "playerbuttons\t1\t\(buttonMask)", "playersend\t1\t0\t0\t0\t0\t0", "playerfragments\t1\t1",
                "playersend\t1\t1\t0\t\(time)\t16\t2",
            ]
        }
        frames(10, players: players)
        for (player, command) in commands {
            steps.append("playercommand\t\(min(player, playerCount - 1))\t\(command)")
            frames(1, players: players)
        }
        frames(70, players: players)
        steps.append("execute\t0")
        frames(5, players: players)
        steps += ["force\tsv_cheats\t1"]
        frames(2, players: players)
        for (player, command) in cheatCommands {
            steps.append("playercommand\t\(min(player, playerCount - 1))\t\(command)")
            frames(1, players: players)
        }
        // The intermission lasts at least five seconds, and at most ten after a player is ready.
        frames(220, players: players)
        return steps
    }

    /// Plays a script and returns every row it wrote.
    ///
    /// - Parameters:
    ///   - execution: How the game module runs.
    ///   - steps: The script's lines, each a replay verb and its tab-separated fields.
    ///   - rewritingRoom: Changes the room's file after the spawn points are written; the default keeps it.
    /// - Returns: For each step its line in the script, what the replay wrote, then the module's state as
    ///   ``ModuleComparison/state(of:root:)`` writes it; last, the console text the game left queued.
    /// - Throws: `EngineError` when the server fails, and the file system's error when the room can't be written.
    static func play(
        _ execution: VMExecution, steps: [String], rewritingRoom: ([UInt8]) throws -> [UInt8] = { $0 }
    ) async throws -> [[String]] {
        let workspace = try TemporaryWorkspace()
        let folders = try workspace.linkRetailArchives()
        let neighbour = #filePath.replacingOccurrences(of: "Quake3ServerTests", with: "Quake3CollisionTests")
        let trace = try ReferenceTrace(named: "collision.txt", besideTestFile: neighbour)
        let room = try #require(trace.steps.first { $0.verb == "loose" && $0.field(0).hasSuffix("maps/room.bsp") })
        let bytes = try rewritingRoom(try roomWithSpawnPoints(Array(room.field(1).gameBytes.dropFirst())))
        try workspace.write(Data(bytes), to: "data/baseq3/maps/room.bsp")
        let root = workspace.root.path(percentEncoded: false)
        var replay = ClientReplay(
            files: try GameFileSystem(folders: folders), environment: ClientReplay.retailEnvironment,
            isSummary: false)
        replay.spawn.execution = execution
        replay.writesPlayerChecksums = false
        var rows: [[String]] = []
        for step in ReferenceTrace(lines: steps.map { "> \($0)"[...] }).steps {
            let written = try await replay.run(step)
            rows.append(["step", step.description])
            // Setting up and spawning print what loading the bytecode does, and the configstrings name the
            // archive that holds it; the state rows below cover both without that.
            if !["serverinit", "spawn"].contains(step.verb) { rows += comparable(written, root: root) }
            guard var server = replay.spawn.server.take() else { continue }
            rows += ModuleComparison.state(of: &server, root: root)
            replay.spawn.server = consume server
        }
        if let server = replay.spawn.server.take() {
            rows.append(["console"] + server.takeConsoleCommands().map(\.text))
            replay.spawn.server = consume server
        }
        return rows
    }

    /// Returns the replay's rows with what only one of the modules writes taken out.
    ///
    /// Printed text becomes a row for each line, without the lines about loading bytecode. Configstring rows go,
    /// as the state rows hold the configstrings without the referenced archives. A packet that carried a game
    /// state, which holds those archives' names, keeps only its label: the `gamestate` row after it gives what
    /// the player read.
    ///
    /// - Parameters:
    ///   - rows: The rows.
    ///   - root: The workspace's folder, which printed paths name.
    /// - Returns: The rows to compare.
    static func comparable(_ rows: [[String]], root: String) -> [[String]] {
        var kept: [[String]] = []
        for (index, row) in rows.enumerated() {
            switch row.first {
            case "print":
                let lines = (row.last ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                kept += lines.filter { line in !ModuleComparison.loadingPrefixes.contains { line.hasPrefix($0) } }
                    .map { ["line", $0.replacingOccurrences(of: root, with: "<root>/")] }
            case "configstring": continue
            case "toclient" where rows[(index + 1)...].first { $0.first != "print" }?.first == "gamestate":
                kept.append(Array(row.prefix(2)))
            default: kept.append(row)
            }
        }
        return kept
    }
}
