// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Plays the events of items, weapons, shots and deaths.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - slot: The entity's slot in ``entities``.
    ///   - position: Where the event happens.
    /// - Returns: Whether the event is one of these.
    /// - Throws: `EngineError` from the event's effects.
    mutating func combatEvent(_ event: EntityEvent, slot: Int, at position: Vector3) throws(EngineError) -> Bool {
        let state = entities[slot].currentState
        let sounds = level.media.sounds
        let direction = ByteDirection.vector(at: Int(state.eventParameter))
        let isOwn = state.number == view.snapshot?.player.clientNumber
        func play(_ sound: Int32, _ channel: SoundChannel) {
            services.startSound(sound, at: nil, entity: state.number, channel: channel.rawValue)
        }
        switch event {
        case .itemPickup: try pickupEvent(state, isGlobal: false)
        case .globalItemPickup: try pickupEvent(state, isGlobal: true)
        case .noAmmunition: if isOwn { outOfAmmunitionChange() }
        case .changeWeapon: play(sounds.selectSound, .automatic)
        case .fireWeapon: try fireWeapon(slot: slot)
        case .useItem0, .useItem1, .useItem2, .useItem3, .useItem4, .useItem5, .useItem6, .useItem7, .useItem8,
            .useItem9, .useItem10, .useItem11, .useItem12, .useItem13, .useItem14:
            try useItem(slot: slot)
        case .teleportIn, .teleportOut:
            play(event == .teleportIn ? sounds.teleInSound : sounds.teleOutSound, .automatic)
            spawnEffect(at: position)
        case .itemPop: play(sounds.respawnSound, .automatic)
        case .itemRespawn:
            entities[slot].miscTime = view.time
            play(sounds.respawnSound, .automatic)
        case .grenadeBounce:
            play(random.next() & 1 != 0 ? sounds.grenadeBounce1Sound : sounds.grenadeBounce2Sound, .automatic)
        case .scorePlum:
            scorePlum(client: state.otherEntity, origin: entities[slot].lerpOrigin, score: state.time)
        case .missileHit:
            try missileHitPlayer(
                weapon: state.weapon, origin: position, direction: direction, entity: state.otherEntity)
        case .missileMiss, .missileMissMetal:
            try missileHitWall(weapon: state.weapon, client: 0, origin: position, direction: direction)
        case .railTrail:
            entities[slot].currentState.weapon = Weapon.railgun.rawValue
            let client = (0..<Int32(Self.clientCount)).contains(state.clientNumber) ? Int(state.clientNumber) : 0
            // id lowers the event's own origin2 by 4 units, as `CG_RailTrail` changes its start in place.
            var start = entities[slot].currentState.origin2
            railTrail(level.clients[client], start: &start, end: state.position.base)
            entities[slot].currentState.origin2 = start
            if state.eventParameter != 255 {
                // `es->weapon` was just set to the railgun; `state` is a copy from before.
                try missileHitWall(
                    weapon: Weapon.railgun.rawValue, client: state.clientNumber, origin: position,
                    direction: direction)
            }
        case .bulletHitWall:
            try bullet(
                end: state.position.base, source: state.otherEntity, normal: direction, isFlesh: false,
                fleshEntity: GameRules.worldEntity)
        case .bulletHitFlesh:
            try bullet(
                end: state.position.base, source: state.otherEntity, normal: .zero, isFlesh: true,
                fleshEntity: state.eventParameter)
        case .shotgun: try shotgunFire(state)
        case .pain: if !isOwn { try painEvent(slot: slot, health: state.eventParameter) }
        case .death1, .death2, .death3:
            let name = QVMFormat.format(
                "*death%i.wav", arguments: [.integer(event.rawValue - EntityEvent.death1.rawValue + 1)])
            play(try customSound(client: state.number, name: name), .voice)
        case .obituary: try obituary(state)
        case .quadSound, .battleSuitSound, .regenerationSound:
            let (powerup, sound): (Powerup, Int32) =
                event == .quadSound
                ? (.quad, sounds.quadSound)
                : event == .battleSuitSound ? (.battleSuit, sounds.protectSound) : (.regeneration, sounds.regenSound)
            if isOwn {
                screen.powerupActive = Int32(powerup.rawValue)
                screen.powerupTime = view.time
            }
            play(sound, .item)
        case .gibPlayer:
            if !EntityFlags(rawValue: state.entityFlags).contains(.kamikaze) { play(sounds.gibSound, .body) }
            gibPlayer(at: entities[slot].lerpOrigin)
        case .stopLoopingSound:
            services.stopLoopingSound(entity: state.number)
            entities[slot].currentState.loopSound = 0
        case .debugLine: addBeam(slot: slot)
        default: return false
        }
        return true
    }

    /// Plays the events that are only sounds: map sounds, announcements and team sounds.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - slot: The entity's slot in ``entities``.
    /// - Returns: Whether the event is one of these.
    /// - Throws: `EngineError` when a sound can't be registered.
    mutating func soundEvent(_ event: EntityEvent, slot: Int) throws(EngineError) -> Bool {
        let state = entities[slot].currentState
        switch event {
        case .generalSound, .globalSound:
            let isGeneral = event == .generalSound
            let entity = isGeneral ? state.number : view.snapshot?.player.clientNumber ?? 0
            let channel = isGeneral ? SoundChannel.voice : SoundChannel.automatic
            var sound = Self.handle(level.gameSounds, state.eventParameter)
            if sound == 0 {
                let name = configurationString(GameConfigurationStrings.sounds + Int(state.eventParameter))
                sound = try customSound(client: state.number, name: name)
            }
            services.startSound(sound, at: nil, entity: entity, channel: channel.rawValue)
        case .globalTeamSound: globalTeamSound(state.eventParameter)
        default: return false
        }
        return true
    }

    /// Queues the announcer's line for a team event, by the local player's team
    /// (`EV_GLOBAL_TEAM_SOUND`, `cg_event.c`).
    ///
    /// - Parameter kind: The team event's number (`GTS_*`).
    private mutating func globalTeamSound(_ kind: Int32) {
        let sounds = level.media.sounds
        let team = level.clients[Int(view.clientNumber) & (Self.clientCount - 1)].team
        let red = Team.red.rawValue
        let blue = Team.blue.rawValue
        let carried = view.snapshot?.player.powerups ?? SIMD16<Int32>()
        switch kind {
        case 0: addBufferedSound(team == red ? sounds.captureYourTeamSound : sounds.captureOpponentSound)
        case 1: addBufferedSound(team == blue ? sounds.captureYourTeamSound : sounds.captureOpponentSound)
        case 2:
            addBufferedSound(team == red ? sounds.returnYourTeamSound : sounds.returnOpponentSound)
            addBufferedSound(sounds.blueFlagReturnedSound)
        case 3:
            addBufferedSound(team == blue ? sounds.returnYourTeamSound : sounds.returnOpponentSound)
            addBufferedSound(sounds.redFlagReturnedSound)
        case 4, 5:
            let otherFlag = kind == 4 ? Powerup.blueFlag : Powerup.redFlag
            if carried[Int(otherFlag.rawValue)] != 0 || carried[Int(Powerup.neutralFlag.rawValue)] != 0 { return }
            let loser = kind == 4 ? blue : red
            let taker = kind == 4 ? red : blue
            if team == loser {
                addBufferedSound(sounds.enemyTookYourFlagSound)
            } else if team == taker {
                addBufferedSound(sounds.yourTeamTookEnemyFlagSound)
            }
        case 6: if team == red { addBufferedSound(sounds.yourBaseIsUnderAttackSound) }
        case 7: if team == blue { addBufferedSound(sounds.yourBaseIsUnderAttackSound) }
        case 8: addBufferedSound(sounds.redScoredSound)
        case 9: addBufferedSound(sounds.blueScoredSound)
        case 10: addBufferedSound(sounds.redLeadsSound)
        case 11: addBufferedSound(sounds.blueLeadsSound)
        case 12: addBufferedSound(sounds.teamsTiedSound)
        default: break
        }
    }
}
