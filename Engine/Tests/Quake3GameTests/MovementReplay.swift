// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Testing

/// The port's shared game rules, run by the steps of a movement capture and written as the rows id's code gives
/// (`Reference/id/movement.c`).
///
/// ```swift
/// var replay = MovementReplay { path in try assets.map(at: path) }
/// for step in trace.steps { #expect(try replay.run(step) == step.rows) }
/// ```
struct MovementReplay {
    /// Returns a map by its path.
    private let loadMap: (String) throws -> BSPFile

    /// The map of the last step `loadmap`.
    private var map: CollisionMap?

    /// Where the last map's players can start, in the order of its entities.
    private var spawnPoints: [Vector3] = []

    /// Creates a replay.
    ///
    /// - Parameter loadMap: Returns a map by its path.
    init(loadMap: @escaping (String) throws -> BSPFile) { self.loadMap = loadMap }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a movement capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    /// - Throws: The decoder's error when a map is damaged, or an expectation's when a step needs a map and none
    ///   is loaded.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "loadmap": return [try load(step.field(0))]
        case "movement": return try move(step)
        case "trajectories": return trajectories(step)
        case "grabs": return grabs(step)
        case "jumppads": return jumpPads(step)
        case "items": return items()
        case "finditem": return [["found", String(found(step))]]
        default: return []
        }
    }

    /// Loads a map and finds its spawn points, as the capture's `SpawnPoint` does.
    ///
    /// - Parameter path: The map's path.
    /// - Returns: The map's checksum and the sizes of its parts.
    /// - Throws: The decoder's error.
    private mutating func load(_ path: String) throws -> [String] {
        let file = try loadMap(path)
        let loaded = try CollisionMap(file)
        map = loaded
        let classes = ["info_player_deathmatch", "info_player_start", "team_CTF_redspawn", "team_CTF_bluespawn"]
        spawnPoints = file.entities.filter { classes.contains($0["classname"] ?? "") }.prefix(256).map { entity in
            let numbers = (entity["origin"] ?? "").split(separator: " ").compactMap { Float($0) }
            return Vector3((0..<3).map { $0 < numbers.count ? numbers[$0] : 0 })
        }
        let sizes = [
            loaded.modelCount, loaded.clusterCount, loaded.areaCount, loaded.leafs.count, loaded.patches.count,
        ]
        return ["map", loaded.checksum.eightHexadecimalDigits] + sizes.map(String.init)
    }

    /// Returns the player that `movement` starts with, changed as its mode says (`SetUpPlayer`).
    ///
    /// - Parameters:
    ///   - origin: Where the player stands.
    ///   - mode: The mode, such as `walk` or `noclip`.
    /// - Returns: The move with its options set, and no command yet.
    private static func setUp(at origin: Vector3, mode: String) -> PlayerMove {
        var player = PlayerState()
        player.origin = origin
        player.gravity = GameRules.defaultGravity
        player.speed = 320
        player.groundEntity = GameRules.noEntity
        player.viewHeight = GameRules.standingViewHeight
        player[.health] = 100
        player[.maximumHealth] = 100
        let weapons: [Weapon] = [.gauntlet, .machineGun, .shotgun, .rocketLauncher, .lightningGun, .railgun]
        player[.weapons] = weapons.reduce(0) { $0 | 1 << $1.rawValue }
        player[.holdableItem] = Int32(GameItem.index(holding: .medkit) ?? 0)
        for (weapon, rounds) in [
            (Weapon.gauntlet, -1), (.machineGun, 30), (.shotgun, 4), (.rocketLauncher, 2), (.railgun, 10),
        ] {
            player[ammunitionFor: weapon.rawValue] = Int32(rounds)
        }
        player.weapon = Weapon.machineGun.rawValue
        var move = PlayerMove(player: player, command: UserCommand())
        switch mode {
        case "flight": move.player[.flight] = 1_000_000
        case "haste": move.player[.haste] = 1_000_000
        case "invulnerable": move.player[.invulnerability] = 1_000_000
        case "noclip": move.player.movement = .noClip
        case "spectator":
            move.player.movement = .spectator
            move.player[.team] = Team.spectator.rawValue
            move.traceMask.remove(.body)
        case "dead":
            move.player.movement = .dead
            move.player[.health] = -10
            move.traceMask = .deadSolid
        case "freeze": move.player.movement = .freeze
        case "fixed": move.isFixed = true
        case "grapple":
            move.player.flags.insert(.grapplePull)
            move.player.grapplePoint = origin + Vector3(200, 0, 100)
        case "quiet": move.noFootsteps = true
        default: break
        }
        return move
    }

    /// Runs `movement seed count start mode`: a player at a spawn point or a place, moving `count` times; each
    /// command writes the player, what the move found, and the player's entity (`Move`).
    ///
    /// - Parameter step: The step.
    /// - Returns: Two rows for each command, or `nospawn` when the map has no spawn point.
    /// - Throws: An expectation's error when no map is loaded.
    private func move(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let loaded = try #require(map)
        var draws = MovementDraws(seed: step.number(0))
        var origin: Vector3
        if step.field(2).contains(" ") {
            origin = Vector3(step.field(2).split(separator: " ").compactMap { Float($0) })
        } else if !spawnPoints.isEmpty {
            origin = spawnPoints[step.number(2) % spawnPoints.count]
            origin.z += 9
        } else {
            return [["nospawn"]]
        }
        let setup = Self.setUp(at: origin, mode: step.field(3))
        var player = setup.player
        var command = UserCommand()
        command.weapon = UInt8(Weapon.machineGun.rawValue)
        var entity = EntityState()
        var world = MapWorld(map: loaded)
        var rows: [[String]] = []
        for _ in 0..<step.number(1) {
            command = draws.command(after: command)
            var move = setup
            move.player = player
            move.command = command
            move.gauntletHit = draws.choice(2) != 0
            move.run(in: &world)
            player = move.player
            let touches = ([String(move.touchedEntities.count)] + move.touchedEntities.map(String.init))
            rows.append([
                "move", StateWords.hexadecimal(StateWords.words(of: player)), touches.joined(separator: ","),
                String(move.waterLevel), String(move.waterType.rawValue, radix: 16),
                StateWords.hexadecimal([move.horizontalSpeed.bitPattern]),
                StateWords.hexadecimal(StateWords.words(of: move.box.minimum) + StateWords.words(of: move.box.maximum)),
            ])
            let extrapolates = draws.choice(4) == 0
            player.write(
                into: &entity, extrapolatingFrom: extrapolates ? command.serverTime : nil,
                snapping: draws.choice(2) != 0)
            rows.append(["entity", StateWords.hexadecimal(StateWords.words(of: entity))])
        }
        return rows
    }
}
