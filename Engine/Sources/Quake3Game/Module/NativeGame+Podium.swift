// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The podium's model (`SP_PODIUM_MODEL`, `g_local.h`).
    static let podiumModel = "models/mapobjects/podium/podium4.md3"

    /// Where the first three players stand on the podium, as forward, right and up from its origin
    /// (`offsetFirst`, `offsetSecond` and `offsetThird`, `g_arenas.c`).
    static let podiumOffsets: [Vector3] = [Vector3(0, 0, 74), Vector3(-10, 60, 54), Vector3(-19, -60, 45)]

    /// How long the winner's celebration lasts, in milliseconds (`TIMER_GESTURE`, `g_arenas.c`).
    static let gestureTime: Int32 = 34 * 66 + 50

    /// Tells the single-player menu how the match went, with a `postgame` console command, for the first
    /// player that isn't a bot (`UpdateTournamentInfo`, `g_arenas.c`).
    ///
    /// The command gives the number of players, the player's client, its accuracy in percent, its impressive,
    /// excellent and humiliation counts, its score and whether the win was perfect, then each player's client,
    /// rank and score, best first.
    ///
    /// - Throws: `EngineError` as ``calculateRanks()`` does.
    mutating func updateTournamentInformation() throws(EngineError) {
        guard
            let human = (0..<max(level.maximumClients, 0)).first(where: {
                entities[$0].isInUse && !entities[$0].shared.serverFlags.contains(.bot)
            })
        else { return }
        try calculateRanks()
        let count = Int32(level.nonSpectatorClientCount)
        var message: String
        let player = clients[human]
        if player.session.team == Team.spectator.rawValue {
            message = QVMFormat.format("postgame %i %i 0 0 0 0 0 0", .integer(count), .integer(Int32(human)))
        } else {
            let accuracy = player.accuracyShots != 0 ? player.accuracyHits &* 100 / player.accuracyShots : 0
            let isPerfect = player.playerState[.rank] == 0 && player.playerState[.killed] == 0
            message = QVMFormat.format(
                "postgame %i %i %i %i %i %i %i %i", .integer(count), .integer(Int32(human)), .integer(accuracy),
                .integer(player.playerState[.impressiveCount]), .integer(player.playerState[.excellentCount]),
                .integer(player.playerState[.gauntletFragCount]), .integer(player.playerState[.score]),
                .integer(isPerfect ? 1 : 0))
        }
        // id measures the message once, before the loop, so only that length limits it.
        let length = message.gameBytes.count
        for index in 0..<level.nonSpectatorClientCount {
            let sorted = Int(level.sortedClients[index])
            let entry = QVMFormat.format(
                " %i %i %i", .integer(Int32(sorted)), .integer(clients[sorted].playerState[.rank]),
                .integer(clients[sorted].playerState[.score]))
            if length + entry.gameBytes.count + 1 >= Self.commandCapacity { break }
            message += entry
        }
        services.executeConsoleText(message, timing: .append)
    }

    /// Spawns the podium in front of the intermission point, with models of the first three players on it, the
    /// winner starting to celebrate after 2 seconds (`SpawnModelsOnVictoryPads`, `g_arenas.c`).
    ///
    /// - Throws: `EngineError` when there is no free entity or the server can't link one.
    mutating func spawnPodium() throws(EngineError) {
        podiumPlayers = [nil, nil, nil]
        let podium = try spawn()
        entities[podium].classname = "podium"
        entities[podium].state.entityType = EntityType.general.rawValue
        entities[podium].state.number = Int32(podium)
        entities[podium].clipMask = Int32(bitPattern: ContentFlags.solid.rawValue)
        entities[podium].shared.contents = Int32(bitPattern: ContentFlags.solid.rawValue)
        entities[podium].state.modelIndex = try modelIndex(Self.podiumModel)
        setOrigin(of: podium, to: podiumOrigin())
        let toView = level.intermissionOrigin - entities[podium].shared.origin
        entities[podium].state.rotation.base.y = GameMath.yaw(of: toView)
        try services.link(handle(of: podium), in: &self)
        entities[podium].think = .placePodium
        entities[podium].nextThink = level.time &+ 100
        for place in 0..<min(level.nonSpectatorClientCount > 2 ? 3 : 2, Self.podiumOffsets.count) {
            let player = Int(level.sortedClients[place])
            let rank = clients[player].playerState[.rank] & ~Self.rankTiedFlag
            let model = try spawnPodiumPlayer(on: podium, place: place, copying: player, rank: rank)
            if place == 0 {
                entities[model].nextThink = level.time &+ 2000
                entities[model].think = .startCelebrating
            }
            podiumPlayers[place] = model
        }
    }

    /// Spawns a model of a player standing on the podium, facing the intermission point
    /// (`SpawnModelOnVictoryPad`, `g_arenas.c`).
    ///
    /// The model shares the player's client, as id's does, and stands idle with its weapon, a machine gun when it
    /// has none.
    ///
    /// - Parameters:
    ///   - podium: The podium.
    ///   - place: The player's place, from 0 for first.
    ///   - player: The player's entity.
    ///   - rank: Its rank, without the tie bit.
    /// - Returns: The model.
    /// - Throws: `EngineError` when there is no free entity or the server can't link it.
    private mutating func spawnPodiumPlayer(
        on podium: Int, place: Int, copying player: Int, rank: Int32
    ) throws(EngineError) -> Int {
        let body = try spawn()
        let source = entities[player]
        entities[body].classname = source.client.map { clients[$0].persistent.netName }
        entities[body].client = source.client
        entities[body].state = source.state
        entities[body].state.entityType = EntityType.player.rawValue
        entities[body].state.entityFlags = 0
        entities[body].state.powerups = 0
        entities[body].state.loopSound = 0
        entities[body].state.number = Int32(body)
        entities[body].timestamp = level.time
        entities[body].isPhysicsObject = true
        entities[body].physicsBounce = 0
        entities[body].state.event = 0
        entities[body].state.position.kind = TrajectoryKind.stationary.rawValue
        entities[body].state.groundEntity = Int32(Self.worldEntity)
        entities[body].state.legsAnimation = Animation.legsIdle.rawValue
        entities[body].state.torsoAnimation = Animation.torsoStand.rawValue
        if entities[body].state.weapon == Weapon.none.rawValue {
            entities[body].state.weapon = Weapon.machineGun.rawValue
        }
        if entities[body].state.weapon == Weapon.gauntlet.rawValue {
            entities[body].state.torsoAnimation = Animation.torsoStand2.rawValue
        }
        entities[body].shared.serverFlags = source.shared.serverFlags
        entities[body].shared.minimums = source.shared.minimums
        entities[body].shared.maximums = source.shared.maximums
        entities[body].shared.worldMinimums = source.shared.worldMinimums
        entities[body].shared.worldMaximums = source.shared.worldMaximums
        entities[body].clipMask = Int32(bitPattern: ContentFlags.solid.union(.playerClip).rawValue)
        entities[body].shared.contents = Int32(bitPattern: ContentFlags.body.rawValue)
        entities[body].shared.owner = source.shared.owner
        entities[body].takesDamage = false
        setOrigin(of: body, to: standingPoint(on: podium, place: place, model: body))
        try services.link(handle(of: body), in: &self)
        entities[body].count = rank
        return body
    }

    /// Turns a podium model to face the intermission point, and returns where it stands on the podium.
    ///
    /// - Parameters:
    ///   - podium: The podium.
    ///   - place: The model's place, from 0 for first.
    ///   - model: The model, whose yaw is set.
    /// - Returns: The model's origin.
    private mutating func standingPoint(on podium: Int, place: Int, model: Int) -> Vector3 {
        let base = entities[podium].shared.origin
        var angles = GameMath.angles(of: level.intermissionOrigin - base)
        angles.x = 0
        angles.z = 0
        entities[model].state.rotation.base = angles
        let axes = GameMath.directions(of: angles)
        let offset = Self.podiumOffsets[place]
        return base + axes.forward * offset.x + axes.right * offset.y + axes.up * offset.z
    }

    /// Returns where the podium stands: `g_podiumDist` units in front of the intermission point and `g_podiumDrop`
    /// below it.
    ///
    /// - Returns: The podium's origin.
    private func podiumOrigin() -> Vector3 {
        let forward = GameMath.directions(of: level.intermissionAngles).forward
        var origin = level.intermissionOrigin + forward * Float(services.variableInteger("g_podiumDist"))
        origin.z -= Float(services.variableInteger("g_podiumDrop"))
        return origin
    }

    /// Moves the podium and its models to follow the intermission point, every frame
    /// (`PodiumPlacementThink`, `g_arenas.c`).
    ///
    /// - Parameter number: The podium.
    mutating func placePodium(_ number: Int) {
        entities[number].nextThink = level.time &+ 100
        setOrigin(of: number, to: podiumOrigin())
        for place in 0..<podiumPlayers.count {
            guard let model = podiumPlayers[place] else { continue }
            setOrigin(of: model, to: standingPoint(on: number, place: place, model: model))
        }
    }

    /// Makes a podium model stand again after its celebration (`CelebrateStop`, `g_arenas.c`).
    ///
    /// - Parameter number: The model.
    mutating func stopCelebrating(_ number: Int) {
        let stand = entities[number].state.weapon == Weapon.gauntlet.rawValue ? Animation.torsoStand2 : .torsoStand
        let toggled = (entities[number].state.torsoAnimation & Animation.toggleBit) ^ Animation.toggleBit
        entities[number].state.torsoAnimation = toggled | stand.rawValue
    }

    /// Makes the winner's podium model gesture and taunt, then stand again (`CelebrateStart`, `g_arenas.c`).
    ///
    /// - Parameter number: The model.
    mutating func startCelebrating(_ number: Int) {
        let toggled = (entities[number].state.torsoAnimation & Animation.toggleBit) ^ Animation.toggleBit
        entities[number].state.torsoAnimation = toggled | Animation.torsoGesture.rawValue
        entities[number].nextThink = level.time &+ Self.gestureTime
        entities[number].think = .stopCelebrating
        addEvent(EntityEvent.taunt.rawValue, parameter: 0, to: number)
    }

    /// Ends the winner's celebration at once, in a single-player game (`Svcmd_AbortPodium_f`, `g_arenas.c`).
    mutating func abortPodium() {
        guard variable(.gameType).integer == GameType.singlePlayer.rawValue, let winner = podiumPlayers[0] else {
            return
        }
        entities[winner].nextThink = level.time
        entities[winner].think = .stopCelebrating
    }
}
