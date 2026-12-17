// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

extension NativeBotTests {
    @Test(
        "Bots die, respawn, watch, stand and reach the intermission as the bytecode's do",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botNodesMatchBytecode() async throws {
        let steps = Self.nodeScript(map: "q3dm17")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(
            bytecode.contains { $0.contains { $0.contains("hit the fraglimit") || $0.contains("Timelimit hit") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the node scenario's script (chunk 14.9d): two bots fighting on an open map until one reaches a
    /// fraglimit of 3 (or the two-minute time limit ends the level), so that they seek, fight, chase, retreat,
    /// die and respawn; a third bot that joins as a spectator and is then forced into the game, so that it
    /// watches and then stands; a player that kills itself now and then; and the intermission after.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func nodeScript(map: String) -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t1", "force\tbot_nochat\t1", "force\tdedicated\t1", "force\tsv_pure\t0",
                "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tfraglimit\t3",
                "force\ttimelimit\t2", "serverinit", "frametime\t5000", "spawn\t\(map)",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
            ], seed: 3400)
        script.frames(20, player: false)
        script.connect()
        for bot in ["sarge 4", "hunter 4", "doom 2 spectator"] {
            script.steps.append("gamecommand\t0\taddbot \(bot)")
            script.frames(20)
        }
        script.frames(100)
        script.steps.append("gamecommand\t0\tforceteam Doom free")
        script.frames(200)
        for _ in 0..<3 {
            script.command("kill")
            script.frames(100)
        }
        // The fraglimit or the time limit ends the level by about here; the bots wait out the intermission.
        script.frames(1600)
        script.frames(200)
        return script.steps
    }
}
