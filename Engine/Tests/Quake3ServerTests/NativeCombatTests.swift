// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module fights as the retail bytecode does (T7.9 for step 7.7d, design doc D-5).
@Suite("Native game module combat")
struct NativeCombatTests {
    @Test(
        "A player kills itself, changes team, and fires every weapon at the room as with the bytecode",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func combatMatchesBytecode() async throws {
        let steps = Self.script()
        let bytecode = try await PlayerComparison.play(.interpreted, steps: steps, rewritingRoom: Self.combatRoom)
        let native = try await PlayerComparison.play(.native, steps: steps, rewritingRoom: Self.combatRoom)
        #expect(bytecode.contains { $0.contains { $0.contains("killed Alice by MOD_SUICIDE") } })
        #expect(bytecode.contains { $0.contains { $0.contains("killed Alice by MOD_ROCKET_SPLASH") } })
        #expect(bytecode.contains { $0.contains { $0.hasPrefix("Item: 0 ") } })
        PlayerComparison.expectEqual(bytecode, native)
    }

    /// Returns the script: one player that kills itself and leaves and rejoins the game, then fires each weapon
    /// in drawn directions in god mode, then four weapons at its own feet without it, then rockets until it dies.
    ///
    /// Without god mode its health is topped up between weapons, until the last rockets, which kill it holding
    /// the launcher, so that it drops it. `g_debugDamage` prints every hurt, so the
    /// rows compare the damage and armour too. Its moves hold every button until it fires, so it presses attack
    /// to respawn.
    ///
    /// - Returns: The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    static func script() -> [String] {
        var script = ComparisonScript(
            steps: [
                "force\tbot_enable\t0", "force\tdedicated\t1", "force\tsv_pure\t0", "force\tg_doWarmup\t0",
                "force\tdmflags\t8", "force\tsv_floodProtect\t0", "force\tg_debugDamage\t1", "serverinit",
                "frametime\t5000", "spawn\troom",
                "force\tsv_referencedPaks\t", "force\tsv_referencedPakNames\t", "force\tsv_cheats\t0",
                "playerconnect\t0\t1001\t\\\\name\\\\Alice\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\sarge\\\\handicap\\\\100",
                "playerbuttons\t0\t\(PlayerComparison.buttonMask)", "playersend\t0\t0\t0\t0\t0\t0",
                "playerfragments\t0\t0", "playersend\t0\t1\t0\t300\t16\t1",
            ], seed: 500)
        script.frames(10)
        script.command("kill")
        script.frames(10)
        script.steps.append("playerbuttons\t0\t-1")
        script.frames(40)
        script.command("team spectator")
        // A player may change team once in five seconds.
        script.frames(100)
        script.command("team free")
        script.steps.append("force\tsv_cheats\t1")
        script.frames(40)
        for text in ["give all", "god"] { script.command(text) }
        fireEveryWeapon(in: &script)
        return script.steps
    }

    /// Adds the shots: each weapon in god mode, four at the player's own feet without it, then rockets until it
    /// dies.
    ///
    /// - Parameter script: The script, with the player in god mode holding every weapon.
    static func fireEveryWeapon(in script: inout ComparisonScript) {
        // Each weapon from the gauntlet to the grappling hook, then the drawn ones again. Masking the buttons with
        // 1 leaves attack held in the moves that draw it, and nothing else.
        script.steps.append("playerbuttons\t0\t1")
        for weapon in 1...10 {
            script.steps.append("playerweapon\t0\t\(weapon)")
            script.frames(40)
        }
        script.steps.append("playerweapon\t0\t-1")
        script.frames(20)
        for text in ["god", "give health", "give armor"] { script.command(text) }
        script.steps.append("playerangles\t0\t16000\t0\t0")
        for weapon in [5, 4, 8, 7] {
            script.steps.append("playerweapon\t0\t\(weapon)")
            script.frames(25)
            script.command("give health")
        }
        script.steps.append("playerweapon\t0\t2")
        script.frames(30)
        // Rockets at its feet until it dies and drops the launcher, then it respawns and fires what it has.
        script.steps.append("playerweapon\t0\t5")
        script.command("give rocket launcher")
        script.frames(200)
    }

    /// The items written into the combat room: some where players spawn, so a player takes them as it spawns,
    /// one hanging in the air, one hidden until a target fires, and one that never comes back.
    static let items = """
        { "classname" "weapon_shotgun" "origin" "-300 0 40" }
        { "classname" "item_health" "origin" "400 0 40" "random" "3" }
        { "classname" "item_armor_shard" "origin" "100 -450 40" }
        { "classname" "item_quad" "origin" "-400 -100 40" }
        { "classname" "ammo_bullets" "origin" "-280 10 40" }
        { "classname" "holdable_medkit" "origin" "410 10 40" "wait" "-1" }
        { "classname" "item_health_mega" "origin" "200 200 80" "spawnflags" "1" }
        { "classname" "item_armor_combat" "origin" "0 0 40" "targetname" "nobody" }

        """

    /// Returns the room's file for combat: walls that take impacts, and ``items``.
    ///
    /// - Parameter room: The room's file, with its spawn points.
    /// - Returns: The new file.
    /// - Throws: `MalformedDataError` when the room has no entity lump.
    static func combatRoom(_ room: [UInt8]) throws -> [UInt8] {
        try PlayerComparison.adding(items, to: impactingWalls(room))
    }

    /// Returns the room's file with the no-impact flag taken off its walls' shader, so shots and missiles hit
    /// them.
    ///
    /// The collision trace's room gives `test/wall` the flag (`SURF_NOIMPACT`, 0x10), with which a missile
    /// vanishes and a bullet leaves no mark.
    ///
    /// - Parameter room: The room's file, with its directory as the BSP header gives it.
    /// - Returns: The file with the flag cleared; a file whose shader lump doesn't fit is returned as it was.
    static func impactingWalls(_ room: [UInt8]) -> [UInt8] {
        let offset = PlayerComparison.littleEndian(room, at: 16)
        let length = PlayerComparison.littleEndian(room, at: 20)
        guard offset >= 0, length >= 0, offset + length <= room.count else { return room }
        var bytes = room
        for record in stride(from: offset, to: offset + length - 71, by: 72)
        where Array(room[record..<(record + 64)].prefix { $0 != 0 }) == Array("test/wall".utf8) {
            bytes[record + 64] &= ~0x10
        }
        return bytes
    }
}
