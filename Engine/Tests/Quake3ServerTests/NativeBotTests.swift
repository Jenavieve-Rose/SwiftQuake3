// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module's bots play as the retail bytecode's do (T14.8 for chunk 14.9a, design
/// doc D-5).
///
/// The script turns bots on, adds two through `addbot` (one at once, one after a delay through the spawn queue),
/// lets `bot_minplayers` add a third, and plays them on `q3dm1` alongside a player; then it kicks one and
/// restarts the map, so that the session strings carry the others over. Every row of the two runs must agree.
@Suite("Native game module bots")
struct NativeBotTests {
    @Test(
        "Bots join, think, move and leave as the bytecode's do",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botsMatchBytecode() async throws {
        let steps = Self.script(map: "q3dm1")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("entered the game") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the script: bots on, a map, two bots by command and one by `bot_minplayers`, a player moving at
    /// random among them, a kick and a `map_restart`.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func script(map: String) -> [String] {
        var steps = [
            "force\tbot_enable\t1", "force\tbot_minplayers\t3", "force\tdedicated\t1", "force\tsv_pure\t0",
            "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0", "serverinit",
            "frametime\t5000", "spawn\t\(map)",
            "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
        ]
        var time = 318
        var seed = 1400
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
        frames(20, player: false)
        steps += [
            "playerconnect\t0\t1001\t\\\\name\\\\Alice\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\sarge\\\\handicap\\\\100",
            "playerbuttons\t0\t-1", "playersend\t0\t0\t0\t0\t0\t0", "playerfragments\t0\t0",
            "playersend\t0\t1\t0\t\(time)\t16\t1",
            "gamecommand\t0\taddbot sarge 3", "gamecommand\t0\taddbot doom 2 free 1500 Marine",
        ]
        for _ in 0..<15 {
            frames(20, player: true)
            steps.append("execute\t0")  // the `addbot` and `kick` lines that `bot_minplayers` queues
        }
        steps.append("gamecommand\t0\tbotlist")
        steps.append("operator\t0\tkick Marine")
        frames(40, player: true)
        steps.append("operator\t0\tmap_restart 0")
        frames(100, player: true)
        return steps
    }
}
