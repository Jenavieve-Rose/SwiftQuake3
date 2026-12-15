// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How far around a player triggers are looked for, in units (`range` in `G_TouchTriggers`).
    static let triggerRange = Vector3(40, 40, 52)

    /// Marks a client in the intermission ready to go on once it presses attack or use (`ClientIntermissionThink`,
    /// `g_active.c`).
    ///
    /// Once ready, a client stays ready.
    ///
    /// - Parameter client: The client's number.
    mutating func thinkInIntermission(_ client: Int) {
        clients[client].playerState.effects.subtract([.talking, .firing])
        clients[client].oldButtons = clients[client].buttons
        clients[client].buttons = clients[client].persistent.command.buttons
        let ready = CommandButtons.attack.rawValue | CommandButtons.useHoldable.rawValue
        if clients[client].buttons & ready & (clients[client].oldButtons ^ clients[client].buttons) != 0 {
            clients[client].isReadyToExit = true
        }
    }

    /// Flies a free spectator through its command, and cycles whom it follows when it presses attack
    /// (`SpectatorThink`, `g_active.c`).
    ///
    /// A spectator flies at 400 units a second, through bodies, and is never linked.
    ///
    /// - Parameters:
    ///   - number: The spectator's entity.
    ///   - command: Its command.
    /// - Throws: `EngineError` when the server stops the module, and `EngineError.drop` as
    ///   ``touchTriggers(of:)`` does.
    mutating func thinkAsSpectator(_ number: Int, command: UserCommand) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if clients[client].session.spectatorState != SpectatorState.following.rawValue {
            clients[client].playerState.movementType = MovementType.spectator.rawValue
            clients[client].playerState.speed = 400
            var move = PlayerMove(player: clients[client].playerState, command: command)
            move.traceMask = ContentFlags.playerSolid.subtracting(.body)
            try self.move(&move)
            clients[client].playerState = move.player
            entities[number].state.origin = clients[client].playerState.origin
            try touchTriggers(of: number)
            try services.unlink(handle(of: number), in: &self)
        }
        clients[client].oldButtons = clients[client].buttons
        clients[client].buttons = command.buttons
        let attack = CommandButtons.attack.rawValue
        if clients[client].buttons & attack != 0 && clients[client].oldButtons & attack == 0 {
            try cycleFollowing(number, step: 1)
        }
    }

    /// Returns `false` after dropping a client idle for `g_inactivity` seconds, warning it ten seconds before;
    /// otherwise, `true` (`ClientInactivityTimer`, `g_active.c`).
    ///
    /// Moving or attacking resets the timer. The local client is never dropped, and with `g_inactivity` 0
    /// everyone gets a minute's grace for when it is turned on.
    ///
    /// - Parameter client: The client's number.
    /// - Returns: Whether the client is still connected.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func checkInactivity(_ client: Int) throws(EngineError) -> Bool {
        let inactivity = variable(.inactivity).integer
        let command = clients[client].persistent.command
        if inactivity == 0 {
            clients[client].inactivityTime = level.time &+ 60 * 1000
            clients[client].isInactivityWarned = false
        } else if command.forward != 0 || command.right != 0 || command.up != 0
            || command.buttons & CommandButtons.attack.rawValue != 0
        {
            clients[client].inactivityTime = level.time &+ inactivity &* 1000
            clients[client].isInactivityWarned = false
        } else if !clients[client].persistent.isLocal {
            if level.time > clients[client].inactivityTime {
                try services.dropClient(client, reason: "Dropped due to inactivity", in: &self)
                return false
            }
            if level.time > clients[client].inactivityTime &- 10000 && !clients[client].isInactivityWarned {
                clients[client].isInactivityWarned = true
                try services.sendServerCommand("cp \"Ten seconds until inactivity drop!\n\"", to: client, in: &self)
            }
        }
        return true
    }

    /// Runs a player's once-a-second actions for each whole second gone: regeneration, or health over the
    /// maximum counting down, and armour over the maximum counting down (`ClientTimerActions`, `g_active.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - milliseconds: The time the player's last move covered.
    mutating func runTimers(_ number: Int, milliseconds: Int32) {
        guard let client = entities[number].client else { return }
        clients[client].timeResidual &+= milliseconds
        while clients[client].timeResidual >= 1000 {
            clients[client].timeResidual -= 1000
            let maximum = clients[client].playerState[.maximumHealth]
            let health = entities[number].health
            if clients[client].playerState[.regeneration] != 0 {
                if health < maximum {
                    entities[number].health = min(health &+ 15, Int32(truncating: Float(maximum) * 1.1))
                    addEvent(EntityEvent.regenerationSound.rawValue, parameter: 0, to: number)
                } else if health < maximum &* 2 {
                    entities[number].health = min(health &+ 5, maximum &* 2)
                    addEvent(EntityEvent.regenerationSound.rawValue, parameter: 0, to: number)
                }
            } else if health > maximum {
                entities[number].health -= 1
            }
            if clients[client].playerState[.armour] > maximum { clients[client].playerState[.armour] -= 1 }
        }
    }

    /// Runs the server's side of the events a player's move made: falling damage, firing, and the holdable
    /// items (`ClientEvents`, `g_active.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - oldEventSequence: The player's event sequence before the move; at most the last two events run.
    /// - Throws: `EngineError` when a fall's damage, a shot or the personal teleporter fails.
    mutating func runEvents(of number: Int, from oldEventSequence: Int32) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let sequence = clients[client].playerState.eventSequence
        var index = max(oldEventSequence, sequence &- GameRules.playerEventCount)
        while index < sequence {
            let slot = Int(index & (GameRules.playerEventCount - 1))
            switch EntityEvent(rawValue: clients[client].playerState.events[slot]) {
            case .mediumFall?, .farFall?:
                if entities[number].state.entityType == EntityType.player.rawValue
                    && variable(.deathmatchFlags).integer & Self.noFallingFlag == 0
                {
                    let isFar = clients[client].playerState.events[slot] == EntityEvent.farFall.rawValue
                    let amount: Int32 = isFar ? 10 : 5
                    entities[number].painDebounceTime = level.time &+ 200
                    try damage(number, inflictor: nil, attacker: nil, amount: amount, method: .falling)
                }
            case .fireWeapon?: try fireWeapon(number)
            case .useItem1?: try usePersonalTeleporter(number)
            case .useItem2?: entities[number].health = clients[client].playerState[.maximumHealth] &+ 25
            default: break
            }
            index &+= 1
        }
    }

    /// Runs the touch of each trigger a living player stands in; a spectator touches only teleporters and doors
    /// (`G_TouchTriggers`, `g_active.c`).
    ///
    /// A player that didn't touch a jump pad in this move forgets the last one.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when the server can't list the entities or a touch fails, and `EngineError.drop`
    ///   for a bot's own touch, which Phase 14 ports.
    mutating func touchTriggers(of number: Int) throws(EngineError) {
        guard let client = entities[number].client, clients[client].playerState[.health] > 0 else { return }
        let origin = clients[client].playerState.origin
        let box = Bounds(minimum: origin - Self.triggerRange, maximum: origin + Self.triggerRange)
        let body = Bounds(
            minimum: origin + entities[number].shared.minimums, maximum: origin + entities[number].shared.maximums)
        let isSpectator = clients[client].session.team == Team.spectator.rawValue
        for hit in try services.entities(in: box, limit: entities.count, in: &self)
        where entities[hit].touch != nil || entities[number].touch != nil {
            let trigger = Int32(bitPattern: ContentFlags.trigger.rawValue)
            guard entities[hit].shared.contents & trigger != 0 else { continue }
            if isSpectator && entities[hit].state.entityType != EntityType.teleportTrigger.rawValue
                && !(entities[hit].touch?.isDoorTrigger ?? false)
            {
                continue
            }
            if entities[hit].state.entityType == EntityType.item.rawValue {
                guard GameItem.isTouched(by: clients[client].playerState, entity: entities[hit].state, at: level.time)
                else { continue }
            } else {
                guard try services.touches(body, entity: handle(of: hit), shape: .box, in: &self) else { continue }
            }
            if let touch = entities[hit].touch { try run(touch, of: hit, by: number) }
            if entities[number].shared.serverFlags.contains(.bot), entities[number].touch != nil {
                throw .drop("The bot library comes in Phase 14: a bot's touch")
            }
        }
        if clients[client].playerState.jumpPadFrame != clients[client].playerState.movementFrameCount {
            clients[client].playerState.jumpPadFrame = 0
            clients[client].playerState.jumpPadEntity = 0
        }
    }

    /// Teleports a player to a spawn point far from where it is, dropping any flag it carries with the seconds
    /// left (`EV_USE_ITEM1` in `ClientEvents`, `g_active.c`).
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` as dropping, choosing the spawn point and teleporting do.
    private mutating func usePersonalTeleporter(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        for flag in [Powerup.redFlag, .blueFlag, .neutralFlag]
        where clients[client].playerState.powerups[Int(flag.rawValue)] != 0 {
            if let index = GameItem.index(granting: flag) {
                let dropped = try dropItem(from: number, item: index, angle: 0)
                let left = (clients[client].playerState.powerups[Int(flag.rawValue)] &- level.time) / 1000
                entities[dropped].count = max(left, 1)
                clients[client].playerState.powerups[Int(flag.rawValue)] = 0
            }
            break
        }
        let spawn = try furthestSpawnPoint(from: clients[client].playerState.origin)
        try teleport(number, to: spawn.origin, facing: spawn.angles)
    }

    /// Runs the touch of each entity a player's move ran into, once each (`ClientImpacts`, `g_active.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - touched: The entities the move touched, in order, perhaps more than once.
    /// - Throws: `EngineError` when a touch fails, and `EngineError.drop` for a bot's own touch, which Phase 14
    ///   ports.
    mutating func touchImpacts(of number: Int, touched: [Int32]) throws(EngineError) {
        let isBot = entities[number].shared.serverFlags.contains(.bot)
        for (index, other) in touched.enumerated() where !touched[..<index].contains(other) {
            if isBot && entities[number].touch != nil {
                throw .drop("The bot library comes in Phase 14: a bot's touch")
            }
            if let touch = entities[Int(other)].touch { try run(touch, of: Int(other), by: number) }
        }
    }

    /// Sends a player's oldest unsent predictable event to every other client, as a temporary entity
    /// (`SendPendingPredictableEvents`, `g_active.c`).
    ///
    /// The player who made the event predicted it, so it isn't sent to that player.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when there is no free entity.
    mutating func sendPendingPredictableEvents(of client: Int) throws(EngineError) {
        var player = clients[client].playerState
        guard player.entityEventSequence < player.eventSequence else { return }
        let slot = Int(player.entityEventSequence & (GameRules.playerEventCount - 1))
        let event = player.events[slot] | ((player.entityEventSequence & 3) << 8)
        let external = player.externalEvent
        player.externalEvent = 0
        let effect = try spawnTemporaryEntity(at: player.origin, event: event)
        let number = entities[effect].state.number
        player.write(into: &entities[effect].state, snapping: true)
        entities[effect].state.number = number
        entities[effect].state.entityType = EntityType.events.rawValue &+ event
        entities[effect].state.entityFlags |= EntityFlags.playerEvent.rawValue
        entities[effect].state.otherEntity = player.clientNumber
        entities[effect].shared.serverFlags.insert(.notSingleClient)
        entities[effect].shared.singleClient = player.clientNumber
        player.externalEvent = external
        clients[client].playerState = player
    }
}
