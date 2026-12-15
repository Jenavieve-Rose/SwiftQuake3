// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Finishes a connected client's frame before the server's snapshots: powerups expire, the world hurts it,
    /// its damage is totalled, and its entity is written (`ClientEndFrame`, `g_active.c`).
    ///
    /// A fast client thinks several times in a frame, a slow one less than once; this runs once a frame for
    /// each. A spectator only copies the player it follows. A client that sent no command for a second shows
    /// the connection-trouble flag.
    ///
    /// ```swift
    /// try game.endClientFrame(0)
    /// ```
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module or the player's damage fails.
    mutating func endClientFrame(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if clients[client].session.team == Team.spectator.rawValue { return try endSpectatorFrame(number) }
        for index in 0..<16 where clients[client].playerState.powerups[index] < level.time {
            clients[client].playerState.powerups[index] = 0
        }
        if level.intermissionTime != 0 { return }
        try applyWorldEffects(to: number)
        applyDamageFeedback(to: number)
        if level.time &- clients[client].lastCommandTime > 1000 {
            entities[number].state.entityFlags |= EntityFlags.connectionTrouble.rawValue
        } else {
            entities[number].state.entityFlags &= ~EntityFlags.connectionTrouble.rawValue
        }
        clients[client].playerState[.health] = entities[number].health
        let isBurning = entities[number].waterLevel != 0 && entities[number].waterType & Self.burningContents != 0
        clients[client].playerState.loopSound = isBurning ? level.frySound : 0
        try writeEntity(of: number)
    }

    /// The liquids that burn, as `Int32` contents: lava and slime.
    static let burningContents = Int32(bitPattern: ContentFlags.lava.union(.slime).rawValue)

    /// Copies the player a following spectator watches, or drops it to a free spectator when that player is
    /// gone (`SpectatorClientEndFrame`, `g_active.c`).
    ///
    /// Following -1 and -2 mean the first and second playing clients; a spectator following one of those is
    /// never dropped.
    ///
    /// - Parameter number: The spectator's entity.
    /// - Throws: `EngineError` as ``beginClient(_:)`` does.
    private mutating func endSpectatorFrame(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if clients[client].session.spectatorState == SpectatorState.following.rawValue {
            var followed = clients[client].session.spectatorClient
            if followed == -1 {
                followed = level.firstFollowed
            } else if followed == -2 {
                followed = level.secondFollowed
            }
            if followed >= 0 {
                let other = clients[Int(followed)]
                if other.persistent.connection == .connected && other.session.team != Team.spectator.rawValue {
                    let votes: EntityFlags = [.voted, .teamVoted]
                    let flags = other.playerState.effects.subtracting(votes)
                        .union(clients[client].playerState.effects.intersection(votes))
                    clients[client].playerState = other.playerState
                    clients[client].playerState.movementFlags |= MovementFlags.follow.rawValue
                    clients[client].playerState.effects = flags
                    return
                }
                if clients[client].session.spectatorClient >= 0 {
                    clients[client].session.spectatorState = SpectatorState.free.rawValue
                    try beginClient(client)
                }
            }
        }
        if clients[client].session.spectatorState == SpectatorState.scoreboard.rawValue {
            clients[client].playerState.movementFlags |= MovementFlags.scoreboard.rawValue
        } else {
            clients[client].playerState.movementFlags &= ~MovementFlags.scoreboard.rawValue
        }
    }

    /// Hurts a player that has run out of air or stands in lava or slime (`P_WorldEffects`, `g_active.c`).
    ///
    /// A player has 12 seconds of air, and the battle suit gives more and keeps the burning off.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` as ``damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` does.
    private mutating func applyWorldEffects(to number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if clients[client].isNoClipping {
            clients[client].airOutTime = level.time &+ 12000
            return
        }
        let waterLevel = entities[number].waterLevel
        let hasSuit = clients[client].playerState[.battleSuit] > level.time
        if waterLevel == 3 {
            if hasSuit { clients[client].airOutTime = level.time &+ 10000 }
            if clients[client].airOutTime < level.time {
                clients[client].airOutTime &+= 1000
                if entities[number].health > 0 { try drown(number) }
            }
        } else {
            clients[client].airOutTime = level.time &+ 12000
            entities[number].damage = 2
        }
        guard waterLevel != 0, entities[number].waterType & Self.burningContents != 0,
            entities[number].health > 0, entities[number].painDebounceTime <= level.time
        else { return }
        guard !hasSuit else { return addEvent(EntityEvent.battleSuitSound.rawValue, parameter: 0, to: number) }
        if entities[number].waterType & Int32(bitPattern: ContentFlags.lava.rawValue) != 0 {
            try damage(number, inflictor: nil, attacker: nil, amount: 30 &* waterLevel, method: .lava)
        }
        if entities[number].waterType & Int32(bitPattern: ContentFlags.slime.rawValue) != 0 {
            try damage(number, inflictor: nil, attacker: nil, amount: 10 &* waterLevel, method: .slime)
        }
    }

    /// Hurts a player out of air, more each second up to 15, with a gurgle in place of its pain sound.
    ///
    /// A player about to drown plays its own drowning sound.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when a sound can't be added, or as
    ///   ``damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` does.
    private mutating func drown(_ number: Int) throws(EngineError) {
        entities[number].damage = min(entities[number].damage &+ 2, 15)
        let name =
            entities[number].health <= entities[number].damage
            ? "*drown.wav" : random.next() & 1 != 0 ? "sound/player/gurp1.wav" : "sound/player/gurp2.wav"
        try playSound(try soundIndex(name), at: number)
        entities[number].painDebounceTime = level.time &+ 200
        try damage(
            number, inflictor: nil, attacker: nil, amount: entities[number].damage, flags: .noArmour, method: .water)
    }

    /// Turns the damage a player took this frame into its pain blend, the direction it came from, and a pain
    /// sound at most every 0.7 seconds (`P_DamageFeedback`, `g_active.c`).
    ///
    /// Damage from the world, such as falling, has no direction: the pitch and yaw are both 255.
    ///
    /// - Parameter number: The player's entity.
    private mutating func applyDamageFeedback(to number: Int) {
        guard let client = entities[number].client,
            clients[client].playerState.movementType != MovementType.dead.rawValue
        else { return }
        let count = Float(clients[client].damageBlood &+ clients[client].damageArmour)
        guard count != 0 else { return }
        if clients[client].isDamageFromWorld {
            clients[client].playerState.damagePitch = 255
            clients[client].playerState.damageYaw = 255
            clients[client].isDamageFromWorld = false
        } else {
            let angles = GameMath.angles(of: clients[client].damageFrom)
            clients[client].playerState.damagePitch = Int32(truncating: angles.x / 360 * 256)
            clients[client].playerState.damageYaw = Int32(truncating: angles.y / 360 * 256)
        }
        if level.time > entities[number].painDebounceTime && entities[number].flags & Self.godModeFlag == 0 {
            entities[number].painDebounceTime = level.time &+ 700
            addEvent(EntityEvent.pain.rawValue, parameter: entities[number].health, to: number)
            clients[client].playerState.damageEvent &+= 1
        }
        clients[client].playerState.damageCount = Int32(truncating: min(count, 255))
        clients[client].damageBlood = 0
        clients[client].damageArmour = 0
        clients[client].damageKnockback = 0
    }

    /// The flag that makes an entity take no damage (`FL_GODMODE`, `g_local.h`).
    static let godModeFlag: Int32 = 0x10

    /// Makes a client follow the next or previous playing client, becoming a spectator first if it plays
    /// (`Cmd_FollowCycle_f`, `g_cmds.c`).
    ///
    /// A tournament player who gives up this way loses. Clients who are spectators or not connected are passed
    /// over; with none to follow, nothing changes.
    ///
    /// - Parameters:
    ///   - number: The client's entity.
    ///   - step: 1 for the next client, -1 for the previous.
    /// - Throws: `EngineError` as ``setTeam(of:to:)`` does, and `EngineError.drop` for any other step.
    mutating func cycleFollowing(_ number: Int, step: Int32) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if variable(.gameType).integer == GameType.tournament.rawValue
            && clients[client].session.team == Team.free.rawValue
        {
            clients[client].session.losses &+= 1
        }
        if clients[client].session.spectatorState == SpectatorState.none.rawValue {
            try setTeam(of: client, to: "spectator")
        }
        guard step == 1 || step == -1 else {
            throw .drop(QVMFormat.format("Cmd_FollowCycle_f: bad dir %i", .integer(step)))
        }
        let original = clients[client].session.spectatorClient
        var candidate = original
        repeat {
            candidate &+= step
            if candidate >= Int32(level.maximumClients) { candidate = 0 }
            if candidate < 0 { candidate = Int32(level.maximumClients) - 1 }
            let other = clients[Int(candidate)]
            if other.persistent.connection != .connected || other.session.team == Team.spectator.rawValue {
                continue
            }
            clients[client].session.spectatorClient = candidate
            clients[client].session.spectatorState = SpectatorState.following.rawValue
            return
        } while candidate != original
    }
}
