// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Host
import Quake3Networking
import Quake3TestSupport
import Testing

/// T13.4: one player on `q3dm1` through the whole host, driven by keys, mouse moves and console lines.
@Suite("T13.4: a scripted session on q3dm1", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct ScriptedSessionTests {
    /// The player's state numbers that the test reads (`bg_public.h`).
    enum Index {
        /// `STAT_HEALTH` in the statistics.
        static let health = 0
        /// `STAT_WEAPONS` in the statistics: a bit for each weapon held.
        static let weapons = 2
        /// `PERS_SPAWN_COUNT` in the persistent numbers: how many times the player has spawned.
        static let spawnCount = 4
        /// `PM_NORMAL`, the movement type of a living player.
        static let normalMovement: Int32 = 0
        /// `PM_DEAD`, the movement type of a dead player.
        static let deadMovement: Int32 = 3
        /// `WP_ROCKET_LAUNCHER`.
        static let rocketLauncher = 5
    }

    /// The weapon items' class names and the weapons they give (`bg_misc.c`).
    static let weaponItems: [String: Int] = [
        "weapon_shotgun": 3, "weapon_grenadelauncher": 4, "weapon_rocketlauncher": 5, "weapon_lightning": 6,
        "weapon_railgun": 7, "weapon_plasmagun": 8, "weapon_bfg": 9,
    ]

    /// The command line the session starts with: `devmap`, for the cheats the script uses, without a warmup.
    static let commandLine = "+set g_doWarmup 0 +devmap q3dm1"

    @Test("The player moves, picks up a weapon, fires, takes damage, dies and respawns")
    func playsALevel() async throws {
        let session = try await HostSession.start(commandLine: Self.commandLine)
        _ = try await Self.play(session)
    }

    /// Plays the script on a session that is starting `q3dm1`, checking each step, and returns the player's state
    /// after every frame.
    ///
    /// The script enters the game, holds the forward key, `setviewpos`es onto the map's first weapon item, selects
    /// and fires it, gives itself a rocket launcher, looks down with a mouse move and fires at its feet, `kill`s
    /// itself, and respawns by firing once the respawn delay is over.
    ///
    /// ```swift
    /// let states = try await ScriptedSessionTests.play(session)
    /// ```
    ///
    /// - Parameter session: The session, started with ``commandLine``.
    /// - Returns: The player's state in the client's latest snapshot after each frame.
    /// - Throws: An error when the player never enters the game or the map can't be read.
    static func play(_ session: HostSession) async throws -> [PlayerState] {
        var states: [PlayerState] = []
        session.onFrame = { states.append(Self.player($0)) }
        defer { session.onFrame = nil }
        let entered = await session.run(until: { $0.client.state == .active }, frames: 600)
        try #require(entered, "\(session.host.takeOutput().suffix(3000))")
        await session.run(frames: 30)
        let start = Self.player(session)
        #expect(start.statistics[Index.health] > 0)

        session.post(.key(.upArrow, isDown: true))
        await session.run(frames: 60)
        session.post(.key(.upArrow, isDown: false))
        await session.run(frames: 10)
        let moved = Self.player(session).origin - start.origin
        #expect(moved.x * moved.x + moved.y * moved.y > 64 * 64, "moved \(moved)")

        let (place, weapon) = try Self.firstWeapon(in: session)
        session.post(.consoleLine("setviewpos \(Int(place.x)) \(Int(place.y)) \(Int(place.z) + 16) 0"))
        let pickedUp = await session.run(
            until: { Self.player($0).statistics[Index.weapons] & (1 << weapon) != 0 }, frames: 60)
        #expect(pickedUp, "weapon \(weapon) at \(place)")

        session.post(.consoleLine("weapon \(weapon)"))
        await session.run(frames: 60)
        let ammunition = Self.player(session).ammunition[weapon]
        session.post(.key(.control, isDown: true))
        await session.run(frames: 40)
        session.post(.key(.control, isDown: false))
        await session.run(frames: 10)
        #expect(Self.player(session).ammunition[weapon] < ammunition, "ammunition of weapon \(weapon)")

        session.post(.consoleLine("give rocket launcher"))
        session.post(.consoleLine("weapon \(Index.rocketLauncher)"))
        session.post(.mouseMoved(horizontal: 0, vertical: 4000))
        await session.run(frames: 60)
        let health = Self.player(session).statistics[Index.health]
        session.post(.key(.control, isDown: true))
        let hurt = await session.run(
            until: { Self.player($0).statistics[Index.health] < health - 10 }, frames: 30)
        session.post(.key(.control, isDown: false))
        #expect(hurt, "health \(Self.player(session).statistics[Index.health]) from \(health)")

        let spawns = Self.player(session).persistent[Index.spawnCount]
        session.post(.consoleLine("kill"))
        let died = await session.run(until: { Self.player($0).movementType == Index.deadMovement }, frames: 30)
        #expect(died)
        #expect(Self.player(session).statistics[Index.health] <= 0)

        await session.run(frames: 130)
        session.post(.key(.control, isDown: true))
        let respawned = await session.run(
            until: { Self.player($0).persistent[Index.spawnCount] > spawns }, frames: 30)
        session.post(.key(.control, isDown: false))
        await session.run(frames: 5)
        #expect(respawned)
        #expect(Self.player(session).movementType == Index.normalMovement)
        #expect(Self.player(session).statistics[Index.health] > 0)
        #expect(session.host.fatalError == nil)
        #expect(session.host.client.state == .active)
        return states
    }

    /// Returns the player's state in the client's latest snapshot.
    ///
    /// - Parameter host: The host.
    /// - Returns: The state the server last sent.
    static func player(_ host: GameHost) -> PlayerState { host.client.level.snapshot.player }

    /// Returns the player's state in the session's client's latest snapshot.
    ///
    /// - Parameter session: The session.
    /// - Returns: The state the server last sent.
    static func player(_ session: HostSession) -> PlayerState { player(session.host) }

    /// Returns the first weapon item among the entities of `q3dm1` and the weapon it gives.
    ///
    /// - Parameter session: The session, whose files have the map.
    /// - Returns: The item's origin in world units, and the weapon's number.
    /// - Throws: An error when the map can't be read or has no weapon.
    static func firstWeapon(in session: HostSession) throws -> (Vector3, Int) {
        let bytes = try #require(try session.host.files.contents(of: "maps/q3dm1.bsp"))
        for entity in try BSPFile(contents: bytes, file: "q3dm1").entities {
            guard let weapon = weaponItems[entity["classname"] ?? ""], let origin = entity["origin"] else { continue }
            let parts = origin.split(separator: " ").compactMap { Float($0) }
            if parts.count == 3 { return (Vector3(parts[0], parts[1], parts[2]), weapon) }
        }
        throw EngineError.drop("q3dm1 has no weapon")
    }
}
