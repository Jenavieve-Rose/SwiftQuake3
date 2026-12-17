// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Host
import Quake3Networking
import Quake3TestSupport
import Testing

/// T14.8: the single-player loop through the whole host, with the retail bytecode as a pure local game runs it.
///
/// Each test starts a host on the retail data, plays `q3dm1` (tier 0's first arena, whose bot is Ranger) and
/// checks what id's `spmap`, `g_bot.c`, `g_arenas.c` and `ui_sppostgame.c` do between them: the arena's bots join
/// at the skill in `g_spSkill`, the end of the match sends `postgame`, and the menu writes the player's finish to
/// `g_spScores<skill>` and the awards to `g_spAwards`.
@Suite("T14.8: single player", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct SinglePlayerTests {
    /// Starts a host with a command line and runs it until the player is in the game and has settled.
    ///
    /// - Parameter commandLine: The engine's command line.
    /// - Returns: The session.
    /// - Throws: An error when the host can't start or the player never enters the game.
    private static func play(_ commandLine: String) async throws -> HostSession {
        let session = try await HostSession.start(commandLine: commandLine)
        let entered = await session.run(until: { $0.client.state == .active }, frames: 600)
        try #require(entered, "\(session.host.takeOutput().suffix(3000))")
        await session.run(frames: 60)
        return session
    }

    /// Runs `status` and returns the names of the bots in its list (`SV_Status_f` shows a bot's address as `bot`).
    ///
    /// - Parameter session: The session.
    /// - Returns: The bots' names with their colour codes, in client order.
    private static func bots(in session: HostSession) async -> [String] {
        _ = session.host.takeOutput()
        session.post(.consoleLine("status"))
        await session.run(frames: 3)
        return session.host.takeOutput().split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count >= 7, fields[fields.count - 3] == "bot" else { return nil }
            return String(fields[3])
        }
    }

    /// Returns a console variable's text.
    ///
    /// - Parameters:
    ///   - name: The variable.
    ///   - session: The session.
    /// - Returns: Its value, or an empty string.
    private static func value(_ name: String, in session: HostSession) -> String {
        session.host.client.variables.string(name)
    }

    @Test("spmap q3dm1 makes a single-player game with the arena's bot at g_spSkill")
    func arenaBotsJoin() async throws {
        let session = try await Self.play("+set g_spSkill 2 +spmap q3dm1")
        #expect(Self.value("g_gametype", in: session) == "2")
        #expect(Self.value("sv_maxclients", in: session) == "8")
        #expect(Self.value("sv_cheats", in: session) == "0")
        let bots = await Self.bots(in: session)
        #expect(bots == ["Ranger^7"], "\(bots)")
        _ = session.host.takeOutput()
        session.post(.consoleLine("dumpuser Ranger"))
        await session.run(frames: 3)
        let information = session.host.takeOutput()
        #expect(information.contains("skill") && information.contains("2.00"), "\(information)")
        #expect(session.host.fatalError == nil)
    }

    @Test("at the fraglimit the client gets postgame and the menu records the finish and the awards")
    func postgameRecordsScore() async throws {
        let session = try await Self.play("+set g_spSkill 2 +spmap q3dm1")
        #expect(Self.value("g_spScores2", in: session).isEmpty)
        session.post(.consoleLine("fraglimit 1"))
        let finished = await session.run(until: { $0.client.variables.string("g_spScores2") != "" }, frames: 6000)
        let output = session.host.takeOutput()
        try #require(finished, "\(output.suffix(2000))")
        let scores = Self.value("g_spScores2", in: session)
        // `UI_SetBestScore`: the arena's key (`l0`, q3dm1 is the first arena) and the player's place of the two.
        #expect(scores.hasPrefix("\\l0\\"), "\(scores)")
        let rank = Int(scores.split(separator: "\\").last ?? "")
        #expect(rank == 1 || rank == 2, "\(scores)")
        await session.run(frames: 30)
        #expect(session.host.client.keyCatchers.contains(.userInterface))
        // `UI_LogAwardData` only writes awards earned: a player with no frags has none.
        let awards = Self.value("g_spAwards", in: session)
        #expect(awards.isEmpty || awards.hasPrefix("\\a"), "\(awards)")
        #expect(session.host.fatalError == nil)
    }

    @Test("addbot adds a bot at the skill given, and kick removes it by name or all at once")
    func addAndKickBots() async throws {
        let session = try await Self.play("+set g_doWarmup 0 +map q3dm1")
        #expect(Self.value("g_gametype", in: session) == "0")
        #expect(await Self.bots(in: session).isEmpty)
        session.post(.consoleLine("addbot sarge 4"))
        session.post(.consoleLine("addbot grunt 1"))
        await session.run(frames: 200)
        let added = await Self.bots(in: session)
        #expect(Set(added) == ["Sarge^7", "Grunt^7"], "\(added)")
        _ = session.host.takeOutput()
        session.post(.consoleLine("dumpuser Sarge"))
        await session.run(frames: 3)
        #expect(session.host.takeOutput().contains("4.00"))
        session.post(.consoleLine("kick Sarge"))
        await session.run(frames: 30)
        #expect(await Self.bots(in: session) == ["Grunt^7"])
        session.post(.consoleLine("kick allbots"))
        await session.run(frames: 30)
        #expect(await Self.bots(in: session).isEmpty)
        #expect(session.host.fatalError == nil)
    }

    @Test("bot_minplayers fills a free-for-all with bots and removes them when it is lowered")
    func minimumPlayers() async throws {
        let session = try await Self.play("+set g_doWarmup 0 +set bot_minplayers 3 +map q3dm1")
        // G_CheckMinimumPlayers adds one bot every ten seconds of game time.
        let filled = await session.run(until: { _ in false }, frames: 1400)
        #expect(!filled)
        let bots = await Self.bots(in: session)
        #expect(bots.count == 2, "\(bots)")
        session.post(.consoleLine("bot_minplayers 2"))
        await session.run(frames: 900)
        #expect(await Self.bots(in: session).count == 1)
        session.post(.consoleLine("bot_minplayers 0"))
        await session.run(frames: 900)
        #expect(await Self.bots(in: session).count == 1)
        #expect(session.host.fatalError == nil)
    }

    /// Returns the origin of the first player entity in the client's latest snapshot that isn't the player's own.
    ///
    /// - Parameter host: The host.
    /// - Returns: The other player's origin, or `nil` when none is in the snapshot.
    private static func otherPlayerOrigin(in host: GameHost) -> Vector3? {
        let level = host.client.level
        let snapshot = level.snapshot
        for index in 0..<snapshot.numberOfEntities {
            let entity = level.parsedEntity(snapshot.firstEntity &+ index)
            // `ET_PLAYER` is 1.
            if entity.entityType == 1, entity.number != snapshot.player.clientNumber { return entity.position.base }
        }
        return nil
    }

    /// Returns the deathmatch spawn points of `q3dm1`, one in each part of the map, where the player can look
    /// for a bot that isn't in its view.
    ///
    /// - Parameter session: The session, whose files have the map.
    /// - Returns: The origins, a little above the floor.
    /// - Throws: An error when the map can't be read or has no spawn point.
    private static func spawnPoints(in session: HostSession) throws -> [Vector3] {
        let bytes = try #require(try session.host.files.contents(of: "maps/q3dm1.bsp"))
        let points = try BSPFile(contents: bytes, file: "q3dm1").entities.compactMap { entity -> Vector3? in
            guard entity["classname"] == "info_player_deathmatch" else { return nil }
            let parts = (entity["origin"] ?? "").split(separator: " ").compactMap { Float($0) }
            return parts.count == 3 ? Vector3(parts[0], parts[1], parts[2] + 8) : nil
        }
        try #require(!points.isEmpty)
        return points
    }

    @Test("winning the last map of tier 0 records first place, the awards and the next tier")
    func winningCompletesTier() async throws {
        let session = try await Self.play("+set g_spSkill 2 +spdevmap q3dm1")
        #expect(Self.value("g_gametype", in: session) == "2")
        // Tier 0 is arenas 0 to 3 (`ARENAS_PER_TIER`); the player has already won the other three at skill 2.
        try session.host.client.variables.set("g_spScores2", to: "\\l1\\1\\l2\\1\\l3\\1")
        for command in ["fraglimit 1", "give all", "god"] { session.post(.consoleLine(command)) }
        await session.run(frames: 30)
        session.post(.consoleLine("weapon 7"))
        await session.run(frames: 60)
        // The player stands beside the bot, level with it and facing it, at the side that isn't in a wall, and
        // holds the railgun's trigger.
        session.post(.key(.control, isDown: true))
        var frame = 0
        var ticks = 0
        let searchPoints = try Self.spawnPoints(in: session)
        session.onFrame = { host in
            ticks += 1
            let place: Vector3
            var yaw: Float = 0
            if let bot = Self.otherPlayerOrigin(in: host) {
                yaw = Float((frame / 20) % 4) * 90
                let radians = yaw * .pi / 180
                place = Vector3(bot.x - 96 * cos(radians), bot.y - 96 * sin(radians), bot.z)
                frame += 1
            } else if ticks % 4 == 0 {
                place = searchPoints[(ticks / 4) % searchPoints.count]
            } else {
                return
            }
            let line = "setviewpos \(Int(place.x)) \(Int(place.y)) \(Int(place.z)) \(Int(yaw))"
            host.link.post(SystemEvent(time: host.frameTime, kind: .consoleLine(line)))
        }
        let won = await session.run(
            until: { $0.client.variables.string("g_spScores2").contains("\\l0\\") }, frames: 1500)
        session.onFrame = nil
        session.post(.key(.control, isDown: false))
        try #require(won, "\(Self.value("g_spScores2", in: session)) \(session.host.takeOutput().suffix(1500))")
        let scores = Self.value("g_spScores2", in: session)
        #expect(scores.contains("\\l0\\1"), "\(scores)")
        // `UI_LogAwardData`: accuracy (a0, one hit in one shot), the frags (a4) and a perfect win (a5, never killed).
        let awards = Self.value("g_spAwards", in: session)
        #expect(awards.contains("\\a4\\1") && awards.contains("\\a5\\1"), "\(awards)")
        // The postgame menu's last phase, after the winner announcement and the awards, shows the tier's video:
        // `UI_TierCompleted` returned 1, so tier 2's video is logged and the level menu opens on its first map.
        await session.run(frames: 1200)
        #expect(Self.value("g_spVideos", in: session).contains("\\tier2\\1"))
        #expect(Self.value("ui_spSelection", in: session) == "4")
        #expect(session.host.fatalError == nil)
    }
}
