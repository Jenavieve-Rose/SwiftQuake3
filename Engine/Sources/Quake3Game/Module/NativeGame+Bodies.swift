// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How long a body lies before it sinks, in milliseconds (`CopyToBodyQue`).
    static let bodyLyingTime: Int32 = 5000

    /// How long after it died a sinking body is hidden, in milliseconds (`BodySink`).
    static let bodySinkingTime: Int32 = 6500

    /// Leaves a copy of a dead player's entity behind in the next body of the queue, so that the player can
    /// respawn (`CopyToBodyQue`, `g_client.c`).
    ///
    /// The player is unlinked first. Nothing is left where the map says not to drop anything. The body plays
    /// the last frame of its death and falls if it was in the air, lies for five seconds, then sinks.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when the server can't link, unlink or find the contents.
    mutating func copyToBodyQueue(_ number: Int) throws(EngineError) {
        try services.unlink(handle(of: number), in: &self)
        let contents = try services.contents(at: entities[number].state.origin, passing: -1, in: &self)
        if contents.contains(.noDrop) { return }
        let body = level.bodyQueue[level.bodyQueueIndex]
        level.bodyQueueIndex = (level.bodyQueueIndex + 1) % Self.bodyQueueSize
        try services.unlink(handle(of: body), in: &self)
        let state = bodyState(of: number, as: body)
        entities[body].state = state
        entities[body].timestamp = level.time
        entities[body].isPhysicsObject = true
        entities[body].physicsBounce = 0
        let player = entities[number].shared
        entities[body].shared.serverFlags = player.serverFlags
        entities[body].shared.minimums = player.minimums
        entities[body].shared.maximums = player.maximums
        entities[body].shared.worldMinimums = player.worldMinimums
        entities[body].shared.worldMaximums = player.worldMaximums
        entities[body].clipMask = Int32(bitPattern: ContentFlags.deadSolid.rawValue)
        entities[body].shared.contents = Int32(bitPattern: ContentFlags.corpse.rawValue)
        entities[body].shared.owner = entities[number].state.number
        entities[body].nextThink = level.time &+ Self.bodyLyingTime
        entities[body].think = .sinkBody
        entities[body].die = .body
        entities[body].takesDamage = entities[number].health > GameRules.gibHealth
        entities[body].shared.origin = state.position.base
        try services.link(handle(of: body), in: &self)
    }

    /// Returns the state a body starts with: the player's, dead, without powerups, sounds or an event, falling if
    /// the player was in the air, and in the last frame of the player's death (part of `CopyToBodyQue`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - body: The body's entity.
    /// - Returns: The body's state.
    private func bodyState(of number: Int, as body: Int) -> EntityState {
        var state = entities[number].state
        state.entityFlags = EntityFlags.dead.rawValue
        state.powerups = 0
        state.loopSound = 0
        state.number = Int32(body)
        if state.groundEntity == GameRules.noEntity {
            state.position.motion = .gravity
            state.position.time = level.time
            state.position.delta = entities[number].client.map { clients[$0].playerState.velocity } ?? .zero
        } else {
            state.position.motion = .stationary
        }
        state.event = 0
        let pose: Animation
        switch Animation(rawValue: state.legsAnimation & ~Animation.toggleBit) {
        case .death1?, .dead1?: pose = .dead1
        case .death2?, .dead2?: pose = .dead2
        default: pose = .dead3
        }
        state.legsAnimation = pose.rawValue
        state.torsoAnimation = pose.rawValue
        return state
    }

    /// Lowers a body a unit every tenth of a second, and hides it 6.5 seconds after it was left (`BodySink`,
    /// `g_client.c`).
    ///
    /// Bodies are never freed: the queue uses them again.
    ///
    /// - Parameter number: The body's entity.
    /// - Throws: `EngineError` when the server can't unlink it.
    mutating func sinkBody(_ number: Int) throws(EngineError) {
        if level.time &- entities[number].timestamp > Self.bodySinkingTime {
            try services.unlink(handle(of: number), in: &self)
            entities[number].isPhysicsObject = false
            return
        }
        entities[number].nextThink = level.time &+ 100
        entities[number].state.position.base.z -= 1
    }

    /// Turns a player to face `angles`, by changing how its commands' angles are offset (`SetClientViewAngle`,
    /// `g_client.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - angles: The view angles, in degrees.
    mutating func setViewAngles(of number: Int, to angles: Vector3) {
        guard let client = entities[number].client else { return }
        let command = clients[client].persistent.command.angles
        var delta = SIMD3<Int32>()
        for axis in 0..<3 {
            delta[axis] = GameMath.angleToShort(angles[axis]) &- Int32(command[axis])
        }
        clients[client].playerState.deltaAngles = delta
        entities[number].state.angles = angles
        clients[client].playerState.viewAngles = angles
    }

    /// Brings a dead player back at a spawn point, leaving its body behind (`respawn`, `g_client.c`).
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when spawning fails.
    mutating func respawn(_ number: Int) throws(EngineError) {
        try copyToBodyQueue(number)
        try spawnClient(number)
        guard let client = entities[number].client else { return }
        let effect = try spawnTemporaryEntity(
            at: clients[client].playerState.origin, event: .teleportIn)
        entities[effect].state.clientNumber = entities[number].state.clientNumber
    }
}
