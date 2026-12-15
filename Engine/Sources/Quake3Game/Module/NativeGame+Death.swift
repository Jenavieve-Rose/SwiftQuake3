// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How long two frags may be apart for an "excellent", in milliseconds (`CARNAGE_REWARD_TIME`, `g_local.h`).
    static let carnageRewardTime: Int32 = 3000

    /// How long an award's sprite shows over a player, in milliseconds (`REWARD_SPRITE_TIME`, `g_local.h`).
    static let rewardSpriteTime: Int32 = 2000

    /// The bit of `PERS_PLAYEREVENTS` that a gauntlet frag turns over for its victim
    /// (`PLAYEREVENT_GAUNTLETREWARD`, `bg_public.h`).
    static let gauntletRewardEvent: Int32 = 0x2

    /// The death animations by ``deathAnimation``, legs and torso alike.
    static let deathAnimations: [Animation] = [.death1, .death2, .death3]

    /// Kills a player: logs and broadcasts the obituary, scores the frag, drops its items, and lays it down or
    /// gibs it (`player_die`, `g_combat.c`).
    ///
    /// A dead player stays shootable, so its corpse can be gibbed. Nothing happens to a player already dead or
    /// during the intermission.
    ///
    /// ```swift
    /// try game.killPlayer(number, inflictor: number, attacker: number, method: .suicide)
    /// ```
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - inflictor: The entity that hit it.
    ///   - attacker: The entity that caused it; the player itself for a suicide.
    ///   - method: What killed it.
    /// - Throws: `EngineError` when the log can't be written or there's no free entity for the obituary or a
    ///   dropped item, and as the flag rules do.
    mutating func killPlayer(_ number: Int, inflictor: Int, attacker: Int, method: MethodOfDeath) throws(EngineError) {
        guard let client = entities[number].client,
            clients[client].playerState.movementType != MovementType.dead.rawValue, level.intermissionTime == 0
        else { return }
        checkAlmostScored(number, attacker: attacker)
        if let hook = clients[client].hook { try freeHook(hook) }
        clients[client].playerState.movementType = MovementType.dead.rawValue
        let killer = try announceDeath(of: number, attacker: attacker, method: method)
        entities[number].enemy = attacker
        clients[client].playerState[.killed] &+= 1
        try scoreFrag(of: number, by: attacker, method: method)
        try awardFragBonuses(target: number, attacker: attacker)
        if method == .suicide, let (flag, team) = carriedFlag(of: client) {
            try returnFlag(of: team)
            clients[client].playerState.powerups[flag] = 0
        }
        let origin = entities[number].shared.origin
        let contents = try services.contents(at: origin, passing: -1, in: &self)
        if !contents.contains(.noDrop) {
            try tossItems(of: number)
        } else if let (_, team) = carriedFlag(of: client) {
            try returnFlag(of: team)
        }
        try sendScoreboard(to: number)
        for other in 0..<level.maximumClients
        where clients[other].persistent.connection == .connected
            && clients[other].session.team == Team.spectator.rawValue
            && clients[other].session.spectatorClient == Int32(number)
        {
            try sendScoreboard(to: other)
        }
        layDown(number, inflictor: inflictor, attacker: attacker)
        let isGibbed =
            entities[number].health <= Self.gibHealth && !contents.contains(.noDrop) && variable(.blood).integer != 0
        if isGibbed || method == .suicide {
            gib(number, killer: killer)
        } else {
            playDeath(of: number, killer: killer)
        }
        try services.link(handle(of: number), in: &self)
    }

    /// Logs a player's death and broadcasts its obituary, and returns the killer's number.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - attacker: The entity that caused it.
    ///   - method: What killed it.
    /// - Returns: The attacker, or the world when the attacker isn't a client.
    /// - Throws: `EngineError` when the log can't be written or there's no free entity for the obituary.
    private mutating func announceDeath(
        of number: Int, attacker: Int, method: MethodOfDeath
    ) throws(EngineError) -> Int32 {
        var killer = Int32(attacker)
        var killerName = entities[attacker].client.map { clients[$0].persistent.netName } ?? "<non-client>"
        if killer < 0 || killer >= Int32(Self.clientLimit) {
            killer = Int32(Self.worldEntity)
            killerName = "<world>"
        }
        let name = entities[number].client.map { clients[$0].persistent.netName } ?? ""
        try logPrint(
            "Kill: %i %i %i: %s killed %s by %s\n", .integer(killer), .integer(Int32(number)),
            .integer(method.rawValue), .string(killerName), .string(name), .string(method.logName))
        let obituary = try spawnTemporaryEntity(at: entities[number].shared.origin, event: .obituary)
        entities[obituary].state.eventParameter = method.rawValue
        entities[obituary].state.otherEntity = Int32(number)
        entities[obituary].state.otherEntity2 = killer
        entities[obituary].shared.serverFlags = .broadcast
        return killer
    }

    /// Scores a frag for the attacker, or takes one from a player that killed itself or a team-mate, with the
    /// gauntlet's humiliation and the "excellent" for two frags close together.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - attacker: The entity that caused it.
    ///   - method: What killed it.
    /// - Throws: `EngineError` as ``addScore(to:at:_:)`` does.
    private mutating func scoreFrag(of number: Int, by attacker: Int, method: MethodOfDeath) throws(EngineError) {
        let origin = entities[number].shared.origin
        guard let shooter = entities[attacker].client else { return try addScore(to: number, at: origin, -1) }
        clients[shooter].lastKilledClient = Int32(number)
        if attacker == number || areTeamMates(number, attacker) { return try addScore(to: attacker, at: origin, -1) }
        try addScore(to: attacker, at: origin, 1)
        if method == .gauntlet {
            clients[shooter].playerState[.gauntletFragCount] &+= 1
            award(.gauntletAward, to: shooter)
            if let victim = entities[number].client {
                clients[victim].playerState[.playerEvents] ^= Self.gauntletRewardEvent
            }
        }
        if level.time &- clients[shooter].lastKillTime < Self.carnageRewardTime {
            clients[shooter].playerState[.excellentCount] &+= 1
            award(.excellentAward, to: shooter)
        }
        clients[shooter].lastKillTime = level.time
    }

    /// Returns the flag a player carries, checking the neutral flag first, and the team it belongs to.
    ///
    /// - Parameter client: The player's client.
    /// - Returns: The flag's powerup slot and its team, or `nil` when it carries none.
    private func carriedFlag(of client: Int) -> (flag: Int, team: Team)? {
        let carried: [(Powerup, Team)] = [(.neutralFlag, .free), (.redFlag, .red), (.blueFlag, .blue)]
        for (powerup, team) in carried where clients[client].playerState.powerups[Int(powerup.rawValue)] != 0 {
            return (Int(powerup.rawValue), team)
        }
        return nil
    }

    /// Shows an award's sprite over a player for a while, in place of any other.
    ///
    /// - Parameters:
    ///   - award: The award's flag.
    ///   - client: The player.
    mutating func award(_ award: EntityFlags, to client: Int) {
        clients[client].playerState.effects.subtract(Self.awards)
        clients[client].playerState.effects.insert(award)
        clients[client].rewardTime = level.time &+ Self.rewardSpriteTime
    }

    /// Adds to a player's score and its team's, outside the warm-up, and shows the change over where it happened
    /// (`AddScore` and `ScorePlum`, `g_combat.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity; an entity that isn't a client scores nothing.
    ///   - origin: Where the score plum shows.
    ///   - score: The points, negative to take some.
    /// - Throws: `EngineError` when there's no free entity for the plum, and as ``calculateRanks()`` does.
    mutating func addScore(to number: Int, at origin: Vector3, _ score: Int32) throws(EngineError) {
        guard let client = entities[number].client, level.warmUpTime == 0 else { return }
        let plum = try spawnTemporaryEntity(at: origin, event: .scorePlum)
        entities[plum].shared.serverFlags.insert(.singleClient)
        entities[plum].shared.singleClient = Int32(number)
        entities[plum].state.otherEntity = Int32(number)
        entities[plum].state.time = score
        clients[client].playerState[.score] &+= score
        if variable(.gameType).integer == GameType.team.rawValue {
            let team = Int(clients[client].playerState[.team])
            level.teamScores[team] &+= score
        }
        try calculateRanks()
    }

    /// Clears a dead player's weapon and powerups, makes it a corpse that turns towards its killer, and sets
    /// when it may respawn.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - inflictor: The entity that hit it.
    ///   - attacker: The entity that caused it.
    private mutating func layDown(_ number: Int, inflictor: Int, attacker: Int) {
        guard let client = entities[number].client else { return }
        entities[number].takesDamage = true
        entities[number].state.weapon = Weapon.none.rawValue
        entities[number].state.powerups = 0
        entities[number].shared.contents = Int32(bitPattern: ContentFlags.corpse.rawValue)
        entities[number].state.angles.x = 0
        entities[number].state.angles.z = 0
        lookAtKiller(number, inflictor: inflictor, attacker: attacker)
        clients[client].playerState.viewAngles = entities[number].state.angles
        entities[number].state.loopSound = 0
        entities[number].shared.maximums.z = -8
        clients[client].respawnTime = level.time &+ 1700
        clients[client].playerState.powerups = SIMD16(repeating: 0)
    }

    /// Turns a dead player's view towards the attacker, or else the inflictor (`LookAtKiller`, `g_combat.c`).
    ///
    /// Only the yaw the client shows a dead player with changes; the view angles are left.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - inflictor: The entity that hit it.
    ///   - attacker: The entity that caused it.
    private mutating func lookAtKiller(_ number: Int, inflictor: Int, attacker: Int) {
        guard let client = entities[number].client else { return }
        let base = entities[number].state.position.base
        let direction: Vector3
        if attacker != number {
            direction = entities[attacker].state.position.base - base
        } else if inflictor != number {
            direction = entities[inflictor].state.position.base - base
        } else {
            clients[client].playerState[.deadYaw] = Int32(truncating: entities[number].state.angles.y)
            return
        }
        clients[client].playerState[.deadYaw] = Int32(truncating: GameMath.yaw(of: direction))
    }

    /// Plays the next of the three death animations and its event for a player that isn't gibbed, and lets its
    /// body be gibbed later.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - killer: The killer's number, the event's parameter.
    private mutating func playDeath(of number: Int, killer: Int32) {
        guard let client = entities[number].client else { return }
        let animation = Self.deathAnimations[deathAnimation].rawValue
        entities[number].health = max(entities[number].health, Self.gibHealth &+ 1)
        let legs = clients[client].playerState.legsAnimation
        let torso = clients[client].playerState.torsoAnimation
        clients[client].playerState.legsAnimation = ((legs & Animation.toggleBit) ^ Animation.toggleBit) | animation
        clients[client].playerState.torsoAnimation = ((torso & Animation.toggleBit) ^ Animation.toggleBit) | animation
        addEvent(EntityEvent.death1.rawValue &+ Int32(deathAnimation), parameter: killer, to: number)
        entities[number].die = .body
        deathAnimation = (deathAnimation + 1) % 3
    }

    /// Bursts a body into gibs: it can't be hurt again and disappears (`GibEntity`, `g_combat.c`).
    ///
    /// id first frees a Kamikaze's timer, which only *Team Arena* makes.
    ///
    /// - Parameters:
    ///   - number: The entity.
    ///   - killer: The killer's number, the event's parameter.
    mutating func gib(_ number: Int, killer: Int32) {
        addEvent(EntityEvent.gibPlayer.rawValue, parameter: killer, to: number)
        entities[number].takesDamage = false
        entities[number].state.entityType = EntityType.invisible.rawValue
        entities[number].shared.contents = 0
    }

    /// Gibs a body in the body queue once its health drops to the gib level, unless `g_blood` is off
    /// (`body_die`, `g_combat.c`).
    ///
    /// - Parameter number: The body's entity.
    mutating func killBody(_ number: Int) {
        guard entities[number].health <= Self.gibHealth else { return }
        guard variable(.blood).integer != 0 else {
            entities[number].health = Self.gibHealth &+ 1
            return
        }
        gib(number, killer: 0)
    }
}
