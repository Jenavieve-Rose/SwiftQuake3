// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

extension NativeBotTests {
    @Test(
        "Bots lead, order and obey in team deathmatch as the bytecode's do",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botsLeadTeamDeathmatchAsBytecode() async throws {
        let steps = Self.teamDeathmatchScript(map: "q3dm7")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("tchat \"") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    @Test(
        "Bots take capture the flag orders from a leader and a player as the bytecode's do",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func botsTakeCaptureTheFlagOrdersAsBytecode() async throws {
        let steps = Self.captureTheFlagOrdersScript(map: "q3ctf2")
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps)
        let native = try await PlayerComparison.play(.native, steps: steps)
        #expect(bytecode.contains { $0.contains { $0.contains("tchat \"") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the team deathmatch scenario's script (chunk 14.9f), in which bots elect leaders and a player
    /// gives them orders.
    ///
    /// Three bots join the red team and two the blue, so that each team's bots find no human leader, ask for one
    /// and one becomes it and pairs its team mates off. The player then joins red, takes the lead and gives orders
    /// by team chat: help, follow, camp, a question about what a bot does and where it is, and a dismissal; then
    /// steps down.
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func teamDeathmatchScript(map: String) -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t1", "force\tg_gametype\t3", "force\tdedicated\t1", "force\tsv_pure\t0",
                "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tfraglimit\t0",
                "force\ttimelimit\t0", "serverinit", "frametime\t5000", "spawn\t\(map)",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
            ], seed: 3100)
        script.frames(20, player: false)
        for bot in ["sarge 3 red", "doom 3 red", "major 2 red", "bitterman 3 blue", "hunter 2 blue"] {
            script.steps.append("gamecommand\t0\taddbot \(bot)")
            script.frames(10, player: false)
        }
        // Long enough for the bots to ask for a leader, announce one and give the first orders.
        script.frames(700, player: false)
        script.connect()
        script.command("team red")
        script.frames(100)
        for order in [
            "I am the leader", "Sarge help me", "Doom follow me", "Major camp here for 2 minutes",
            "Sarge what are you doing?", "Doom where are you?", "Major lead the way", "Sarge dismissed",
            "who is the leader?", "I quit being the leader",
        ] {
            script.command("say_team \(order)")
            script.frames(150)
        }
        script.frames(600)
        return script.steps
    }

    /// Returns the capture the flag orders scenario's script (chunk 14.9f), in which bot leaders and a player give
    /// orders as the flags move.
    ///
    /// Three bots join the player's red team and three the blue, so that a bot leads each team. The player tells
    /// the red bots its task preference, to defend the base, get the flag, return it, patrol between key areas and
    /// remember a checkpoint, and both teams play long enough for flags to be taken and the strategy to change.
    ///
    /// - Parameter map: The capture the flag map's name.
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func captureTheFlagOrdersScript(map: String) -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t1", "force\tg_gametype\t4", "force\tdedicated\t1", "force\tsv_pure\t0",
                "force\tg_doWarmup\t0", "force\tdmflags\t0", "force\tsv_floodProtect\t0", "force\tcapturelimit\t0",
                "force\ttimelimit\t0", "serverinit", "frametime\t5000", "spawn\t\(map)",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t",
            ], seed: 3300)
        script.frames(20, player: false)
        script.connect()
        script.command("team red")
        for bot in ["sarge 3 red", "doom 4 red", "major 2 red", "bitterman 3 blue", "hunter 2 blue", "visor 3 blue"] {
            script.steps.append("gamecommand\t0\taddbot \(bot)")
            script.frames(20)
        }
        script.frames(400)
        for order in [
            "I am the leader", "I want to be on defense", "Sarge defend the base", "Doom get the flag",
            "Major return the flag", "everyone help me", "Sarge patrol from red flag to blue flag and back",
            "checkpoint middle is at 0 0 0", "Doom what are you doing?", "I quit being the leader",
        ] {
            script.command("say_team \(order)")
            script.frames(150)
        }
        // Long enough for flags to be taken and returned and for a leader's strategy to change.
        script.frames(5000)
        return script.steps
    }
}
