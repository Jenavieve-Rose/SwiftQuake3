// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

extension NativeBotTests {
    @Test(
        "Bots play capture the flag as the bytecode's do: taking, escorting, returning and defending",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botsPlayCaptureTheFlagAsBytecode() async throws {
        let steps = Self.captureTheFlagScript(map: "q3ctf1")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("entered the game") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the capture the flag scenario's script (chunk 14.9b): two bots on each team of a capture the flag
    /// game with a player who watches, long enough for the bots to take, escort, return and defend the flags, so
    /// that their team goals, enemies, visibility and feelings all run.
    ///
    /// - Parameter map: The capture the flag map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func captureTheFlagScript(map: String) -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t1", "force\tg_gametype\t4", "force\tdedicated\t1", "force\tsv_pure\t0",
                "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tcapturelimit\t0",
                "force\ttimelimit\t0", "serverinit", "frametime\t5000", "spawn\t\(map)",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
            ], seed: 2900)
        script.frames(20, player: false)
        script.connect()
        script.command("team spectator")
        for bot in ["sarge 3 red", "doom 4 blue", "major 2 red", "bitterman 3 blue"] {
            script.steps.append("gamecommand\t0\taddbot \(bot)")
            script.frames(20)
        }
        script.frames(1500)
        return script.steps
    }
}
