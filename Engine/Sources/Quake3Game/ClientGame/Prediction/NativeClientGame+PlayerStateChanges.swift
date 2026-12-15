// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Reacts to the local player's state changing: a new client, damage, a respawn, sounds, ammunition,
    /// events and crouching (`CG_TransitionPlayerState`, `cg_playerstate.c`).
    ///
    /// - Parameters:
    ///   - state: The new state.
    ///   - old: The state before it; a different client makes the old state the new one.
    /// - Throws: `EngineError` when an event's work fails.
    mutating func transitionPlayerState(_ state: PlayerState, from old: PlayerState) throws(EngineError) {
        var old = old
        if state.clientNumber != old.clientNumber {
            view.isThisFrameTeleport = true
            old = state
        }
        if state.damageEvent != old.damageEvent && state.damageCount != 0 {
            damageFeedback(yawByte: state.damageYaw, pitchByte: state.damagePitch, damage: state.damageCount)
        }
        if state[.spawnCount] != old[.spawnCount] { respawn() }
        if view.isMapRestart {
            respawn()
            view.isMapRestart = false
        }
        if view.snapshot?.player.movementType != MovementType.intermission.rawValue
            && state[.team] != Team.spectator.rawValue
        {
            try checkLocalSounds(state, old: old)
        }
        checkAmmunition()
        try checkPlayerStateEvents(state, old: old)
        if state.viewHeight != old.viewHeight {
            view.duckChange = Float(state.viewHeight - old.viewHeight)
            view.duckTime = view.time
        }
    }

    /// Warns with a sound when the player's weapons run low or out (`CG_CheckAmmo`, `cg_playerstate.c`).
    ///
    /// Each round of a slow weapon counts 1000 and of a fast one 200; 5000 in all is enough.
    mutating func checkAmmunition() {
        guard let player = view.snapshot?.player else { return }
        let weapons = player[.weapons]
        var total: Int32 = 0
        for weapon in Weapon.machineGun.rawValue..<Weapon.count where weapons & (1 << weapon) != 0 {
            switch Weapon(rawValue: weapon) {
            case .rocketLauncher, .grenadeLauncher, .railgun, .shotgun:
                total += player[ammunitionFor: weapon] * 1000
            default:
                total += player[ammunitionFor: weapon] * 200
            }
            if total >= 5000 {
                screen.lowAmmunitionWarning = 0
                return
            }
        }
        let previous = screen.lowAmmunitionWarning
        screen.lowAmmunitionWarning = total == 0 ? 2 : 1
        if screen.lowAmmunitionWarning != previous {
            services.startLocalSound(level.media.sounds.noAmmoSound, channel: SoundChannel.localSound.rawValue)
        }
    }

    /// Kicks the view and points the damage indicator toward where damage came from
    /// (`CG_DamageFeedback`, `cg_playerstate.c`).
    ///
    /// - Parameters:
    ///   - yawByte: The direction's yaw, 0 to 255 for a turn; 255 with a pitch of 255 means no direction.
    ///   - pitchByte: The direction's pitch, 0 to 255 for a turn.
    ///   - damage: The damage taken.
    mutating func damageFeedback(yawByte: Int32, pitchByte: Int32, damage: Int32) {
        screen.attackerTime = view.time
        let health = view.snapshot?.player[.health] ?? 0
        let scale: Float = health < 40 ? 1 : 40 / Float(health)
        var kick = Float(damage) * scale
        if kick < 5 { kick = 5 }
        if kick > 10 { kick = 10 }
        if yawByte == 255 && pitchByte == 255 {
            screen.damageX = 0
            screen.damageY = 0
            view.damageKickRoll = 0
            view.damageKickPitch = -kick
        } else {
            let pitch = Float(pitchByte) / 255 * 360
            let yaw = Float(yawByte) / 255 * 360
            let direction = Vector3.zero - GameMath.directions(of: Vector3(pitch, yaw, 0)).forward
            var front = direction.dot(view.renderView.axis.forward)
            let left = direction.dot(view.renderView.axis.left)
            let up = direction.dot(view.renderView.axis.up)
            var distance = Vector3(front, left, 0).length
            if distance < 0.1 { distance = 0.1 }
            view.damageKickRoll = kick * left
            view.damageKickPitch = -kick * front
            if front <= 0.1 { front = 0.1 }
            screen.damageX = -left / front
            screen.damageY = up / distance
        }
        screen.damageX = min(max(screen.damageX, -1), 1)
        screen.damageY = min(max(screen.damageY, -1), 1)
        if kick > 10 { kick = 10 }
        screen.damageValue = kick
        view.damageKickTime = Float(view.time + Self.damageTime)
        screen.damageTime = Float(view.snapshot?.serverTime ?? 0)
    }

    /// Notes a respawn: no prediction error is kept, and the weapon shown is the one held
    /// (`CG_Respawn`, `cg_playerstate.c`).
    mutating func respawn() {
        view.isThisFrameTeleport = true
        screen.weaponSelectTime = view.time
        view.weaponSelect = view.snapshot?.player.weapon ?? 0
    }

    /// Plays the events the local player's state carries that the old state didn't
    /// (`CG_CheckPlayerstateEvents`, `cg_playerstate.c`).
    ///
    /// - Parameters:
    ///   - state: The new state.
    ///   - old: The state before it.
    /// - Throws: `EngineError` when an event's work fails.
    mutating func checkPlayerStateEvents(_ state: PlayerState, old: PlayerState) throws(EngineError) {
        if state.externalEvent != 0 && state.externalEvent != old.externalEvent {
            let index = Int(state.clientNumber)
            entities[index].currentState.event = state.externalEvent
            entities[index].currentState.eventParameter = state.externalEventParameter
            try entityEvent(slot: index, at: entities[index].lerpOrigin)
        }
        let count = GameRules.playerEventCount
        for sequence in (state.eventSequence - count)..<state.eventSequence {
            let slot = Int(sequence & (count - 1))
            guard
                sequence >= old.eventSequence
                    || (sequence > old.eventSequence - count && state.events[slot] != old.events[slot])
            else { continue }
            let event = state.events[slot]
            entities[Self.predictedSlot].currentState.event = event
            entities[Self.predictedSlot].currentState.eventParameter = state.eventParameters[slot]
            try entityEvent(slot: Self.predictedSlot, at: entities[Self.predictedSlot].lerpOrigin)
            view.predictableEvents[Int(sequence & Int32(ClientGameView.predictedEventCount - 1))] = event
            view.eventSequence += 1
        }
    }

    /// Plays again the predicted events the server changed (`CG_CheckChangedPredictableEvents`).
    ///
    /// - Parameter state: The player's state from the new snapshot.
    /// - Throws: `EngineError` when an event's work fails.
    mutating func checkChangedPredictableEvents(_ state: PlayerState) throws(EngineError) {
        let count = GameRules.playerEventCount
        let predicted = Int32(ClientGameView.predictedEventCount)
        for sequence in (state.eventSequence - count)..<state.eventSequence {
            if sequence >= view.eventSequence { continue }
            guard sequence > view.eventSequence - predicted else { continue }
            let slot = Int(sequence & (count - 1))
            let kept = Int(sequence & (predicted - 1))
            guard state.events[slot] != view.predictableEvents[kept] else { continue }
            let event = state.events[slot]
            entities[Self.predictedSlot].currentState.event = event
            entities[Self.predictedSlot].currentState.eventParameter = state.eventParameters[slot]
            try entityEvent(slot: Self.predictedSlot, at: entities[Self.predictedSlot].lerpOrigin)
            view.predictableEvents[kept] = event
            if variable(.showMisses).integer != 0 { print("WARNING: changed predicted event\n") }
        }
    }

    /// The milliseconds the view kicks after damage (`DAMAGE_TIME`).
    static let damageTime: Int32 = 500
}
