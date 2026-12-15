// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The entity flag of a spawn point bots don't use (`FL_NO_BOTS`, `g_local.h`).
    static let noBotsFlag: Int32 = 0x2000

    /// The entity flag of a spawn point people don't use (`FL_NO_HUMANS`, `g_local.h`).
    static let noHumansFlag: Int32 = 0x4000

    /// The box around a player's origin while it stands (`playerMins` and `playerMaxs`, `g_client.c`).
    static let playerBox = Bounds(minimum: Vector3(-15, -15, -24), maximum: Vector3(15, 15, 32))

    /// The most spawn points ``furthestSpawnPoint(from:)`` chooses among.
    static let spawnChoiceLimit = 64

    /// The class name every spawn point has once it spawns.
    static let spawnPointClass = "info_player_deathmatch"

    /// Sets up a spawn point's flags from its `nobots` and `nohumans` keys (`SP_info_player_deathmatch`,
    /// `g_client.c`).
    ///
    /// - Parameter number: The spawn point.
    mutating func spawnDeathmatchPoint(_ number: Int) {
        if spawnInteger("nobots", default: "0") != 0 { entities[number].flags |= Self.noBotsFlag }
        if spawnInteger("nohumans", default: "0") != 0 { entities[number].flags |= Self.noHumansFlag }
    }

    /// Returns whether a player at a spawn point would touch another (`SpotWouldTelefrag`, `g_client.c`).
    ///
    /// - Parameter number: The spawn point.
    /// - Returns: `true` if a client's entity is in the box; otherwise, `false`.
    /// - Throws: `EngineError` when the server can't list the entities.
    mutating func wouldTelefrag(at number: Int) throws(EngineError) -> Bool {
        let origin = entities[number].state.origin
        let box = Bounds(minimum: origin + Self.playerBox.minimum, maximum: origin + Self.playerBox.maximum)
        return try services.entities(in: box, limit: entities.count, in: &self).contains {
            entities[$0].client != nil
        }
    }

    /// Chooses at random among the half of the free spawn points furthest from a place
    /// (`SelectRandomFurthestSpawnPoint`, `g_client.c`).
    ///
    /// The points are kept in order of distance, furthest first, and at most 64 of them; a nearer point that
    /// comes when the list is full is passed over. When every point would telefrag, the first is taken.
    ///
    /// - Parameter avoided: The place to stay away from, such as where the player died.
    /// - Returns: The spawn point, and the origin 9 units above it and the angles to start with.
    /// - Throws: `EngineError.drop` when the map has no spawn point, and `EngineError` when the server can't list
    ///   entities.
    mutating func furthestSpawnPoint(
        from avoided: Vector3
    ) throws(EngineError) -> (point: Int, origin: Vector3, angles: Vector3) {
        var spots: [(distance: Float, point: Int)] = []
        var found: Int?
        while let spot = find(Self.spawnPointClass, after: found, in: \.classname) {
            found = spot
            if try wouldTelefrag(at: spot) { continue }
            let distance = (entities[spot].state.origin - avoided).length
            if let index = spots.firstIndex(where: { distance > $0.distance }) {
                // id makes room by dropping the last when the list is full.
                if spots.count >= Self.spawnChoiceLimit { spots.removeLast() }
                spots.insert((distance, spot), at: index)
            } else if spots.count < Self.spawnChoiceLimit {
                spots.append((distance, spot))
            }
        }
        guard !spots.isEmpty else {
            guard let spot = find(Self.spawnPointClass, after: nil, in: \.classname) else {
                throw .drop("Couldn't find a spawn point")
            }
            return place(at: spot)
        }
        let choice = Int(Int32(truncating: random.fraction() * Float(Int32(spots.count) / 2)))
        return place(at: spots[choice].point)
    }

    /// Returns a spawn point with where a player starts at it: 9 units above it, facing its way.
    ///
    /// - Parameter number: The spawn point.
    /// - Returns: The spawn point, the origin and the angles.
    func place(at number: Int) -> (point: Int, origin: Vector3, angles: Vector3) {
        var origin = entities[number].state.origin
        origin.z += 9
        return (number, origin, entities[number].state.angles)
    }

    /// Chooses the first spawn point marked as initial, unless a player is there (`SelectInitialSpawnPoint`,
    /// `g_client.c`).
    ///
    /// - Returns: The spawn point, the origin and the angles, as ``furthestSpawnPoint(from:)`` gives them when
    ///   there is no free initial point.
    /// - Throws: `EngineError` as ``furthestSpawnPoint(from:)`` does.
    mutating func initialSpawnPoint() throws(EngineError) -> (point: Int, origin: Vector3, angles: Vector3) {
        var spot: Int?
        repeat {
            spot = find(Self.spawnPointClass, after: spot, in: \.classname)
        } while spot.map { entities[$0].spawnFlags & 1 == 0 } ?? false
        guard let spot, !(try wouldTelefrag(at: spot)) else { return try furthestSpawnPoint(from: .zero) }
        return place(at: spot)
    }

    /// Sets the level's intermission view from the map (`FindIntermissionPoint`, `g_main.c`).
    ///
    /// The first `info_player_intermission` is the place, and the angles look at its target. Without one, the
    /// view is a spawn point's, chosen as a player's would be.
    ///
    /// - Throws: `EngineError` as ``furthestSpawnPoint(from:)`` does.
    mutating func findIntermissionPoint() throws(EngineError) {
        guard let point = find("info_player_intermission", after: nil, in: \.classname) else {
            let spawn = try furthestSpawnPoint(from: .zero)
            level.intermissionOrigin = spawn.origin
            level.intermissionAngles = spawn.angles
            return
        }
        level.intermissionOrigin = entities[point].state.origin
        level.intermissionAngles = entities[point].state.angles
        guard let target = entities[point].target, let aim = pickTarget(named: target) else { return }
        let direction = entities[aim].state.origin - level.intermissionOrigin
        level.intermissionAngles = GameMath.angles(of: direction)
    }
}
