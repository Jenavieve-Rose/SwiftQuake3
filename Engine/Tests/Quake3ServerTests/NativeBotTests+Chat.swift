// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

extension NativeBotTests {
    @Test(
        "Bots chat as the bytecode's do: entering, killing, dying, leaving and at the level's end",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botsChatAsBytecode() async throws {
        let steps = Self.chatScript(map: "q3dm17")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("chat \"") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the chat scenario's script (chunk 14.9e): `bot_fastchat 1` so that every chance passes, three
    /// bots entering a one-minute free-for-all with a player, the player killing itself now and then so the bots
    /// chat about deaths and kills, one bot kicked so it says goodbye, and the time limit ending the level.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func chatScript(map: String) -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t1", "force\tbot_fastchat\t1", "force\tbot_nochat\t0", "force\tdedicated\t1",
                "force\tsv_pure\t0", "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0",
                "force\ttimelimit\t1", "force\tfraglimit\t0", "serverinit", "frametime\t5000", "spawn\t\(map)",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
            ], seed: 2400)
        script.frames(20, player: false)
        script.connect()
        for bot in ["sarge 3", "doom 4", "major 2"] {
            script.steps.append("gamecommand\t0\taddbot \(bot)")
            script.frames(20)
        }
        for _ in 0..<6 {
            script.frames(100)
            script.command("kill")
        }
        script.steps.append("operator\t0\tkick Major")
        script.frames(400)
        // The time limit ends the level about here; the bots chat through the intermission.
        script.frames(200)
        return script.steps
    }
}
