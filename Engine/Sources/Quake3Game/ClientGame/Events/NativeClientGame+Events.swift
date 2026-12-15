// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Runs an entity's event if it is new: a temporary event entity's once, or a change of a lasting
    /// entity's event (`CG_CheckEvents`, `cg_event.c`).
    ///
    /// The entity is placed where the snapshot has it before the event plays.
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    /// - Throws: `EngineError` from the event.
    mutating func checkEvents(_ slot: Int) throws(EngineError) {
        let type = entities[slot].currentState.entityType
        if type > Self.firstEventType {
            if entities[slot].previousEvent != 0 { return }
            if EntityFlags(rawValue: entities[slot].currentState.entityFlags).contains(.playerEvent) {
                entities[slot].currentState.number = entities[slot].currentState.otherEntity
            }
            entities[slot].previousEvent = 1
            entities[slot].currentState.event = type - Self.firstEventType
        } else {
            let event = entities[slot].currentState.event
            if event == entities[slot].previousEvent { return }
            entities[slot].previousEvent = event
            if event & ~EntityEvent.sequenceBits == 0 { return }
        }
        guard let snapshot = view.snapshot else { return }
        entities[slot].lerpOrigin = entities[slot].currentState.position.position(at: snapshot.serverTime)
        setEntitySoundPosition(slot: slot)
        try entityEvent(slot: slot, at: entities[slot].lerpOrigin)
    }

    /// Plays an entity's event: its sounds and effects, and what it changes in the view
    /// (`CG_EntityEvent`, `cg_event.c`).
    ///
    /// With `cg_debugEvents` each event's name is printed.
    ///
    /// - Parameters:
    ///   - slot: The entity's slot in ``entities``; ``predictedSlot`` for the local player's predicted events.
    ///   - position: Where the event happens.
    /// - Throws: `EngineError.drop(_:)` for an unknown event, or `EngineError` from its effects.
    mutating func entityEvent(slot: Int, at position: Vector3) throws(EngineError) {
        let state = entities[slot].currentState
        let number = state.event & ~EntityEvent.sequenceBits
        let isDebugging = variable(.debugEvents).integer != 0
        if isDebugging { print("ent:%3i  event:%3i ", .integer(state.number), .integer(number)) }
        guard number != 0 else {
            if isDebugging { print("ZEROEVENT\n") }
            return
        }
        let event = EntityEvent(rawValue: number)
        if isDebugging { print("%s\n", .string(Self.debugName(event, number: number))) }
        if let event, try movementEvent(event, slot: slot) { return }
        if let event, try combatEvent(event, slot: slot, at: position) { return }
        if let event, try soundEvent(event, slot: slot) { return }
        throw error("Unknown event: %i", .integer(number))
    }

    /// Returns the name `CG_EntityEvent` prints for an event with `cg_debugEvents`.
    ///
    /// - Parameters:
    ///   - event: The event, or `nil` for a number none has.
    ///   - number: The event's number.
    /// - Returns: The name, such as `EV_FOOTSTEP`, or `UNKNOWN`.
    private static func debugName(_ event: EntityEvent?, number: Int32) -> String {
        guard let event else { return "UNKNOWN" }
        switch event {
        case .stepUp4, .stepUp8, .stepUp12, .stepUp16: return "EV_STEP"
        case .death1, .death2, .death3: return "EV_DEATHx"
        case .globalTeamSound: return "EV_GLOBAL_TEAM_SOUND"
        case .useItem15, .proximityMineStick, .proximityMineTrigger, .kamikaze, .obeliskExplode, .obeliskPain,
            .invulnerabilityImpact, .juiced, .lightningBolt, .bullet, .tauntYes, .tauntNo, .tauntFollowMe,
            .tauntGetFlag, .tauntGuardBase, .tauntPatrol, .none:
            return "UNKNOWN"
        default: return event.idName
        }
    }

    /// Plays the events of a player's movement: steps, falls, jumps, water and teleports.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - slot: The entity's slot in ``entities``.
    /// - Returns: Whether the event is one of these.
    /// - Throws: `EngineError` when a custom sound is unknown.
    private mutating func movementEvent(_ event: EntityEvent, slot: Int) throws(EngineError) -> Bool {
        let state = entities[slot].currentState
        let client = (0..<Int32(Self.clientCount)).contains(state.clientNumber) ? state.clientNumber : 0
        let information = level.clients[Int(client)]
        let sounds = level.media.sounds
        let isLocal = client == view.predictedPlayerState.clientNumber
        func play(_ sound: Int32, _ channel: SoundChannel) {
            services.startSound(sound, at: nil, entity: state.number, channel: channel.rawValue)
        }
        func custom(_ name: String) throws(EngineError) -> Int32 { try customSound(client: state.number, name: name) }
        switch event {
        case .footstep, .metalFootstep, .footSplash, .footWade, .swim:
            if variable(.footsteps).integer != 0 {
                let kind =
                    event == .footstep
                    ? Int(information.footsteps.rawValue)
                    : event == .metalFootstep ? Int(Footstep.metal.rawValue) : Int(Footstep.splash.rawValue)
                play(sounds.footsteps[kind][Int(random.next() & 3)], .body)
            }
        case .shortFall, .mediumFall, .farFall:
            switch event {
            case .shortFall: play(sounds.landSound, .automatic)
            case .mediumFall: play(try custom("*pain100_1.wav"), .voice)
            default:
                play(try custom("*fall1.wav"), .automatic)
                entities[slot].player.painTime = view.time
            }
            if isLocal {
                view.landChange = event == .shortFall ? -8 : event == .mediumFall ? -16 : -24
                view.landTime = view.time
            }
        case .stepUp4, .stepUp8, .stepUp12, .stepUp16:
            stepEvent(event, isLocal: isLocal)
        case .jumpPad:
            _ = smokePuff(
                at: entities[slot].lerpOrigin, velocity: Vector3(0, 0, 1), radius: 32, colour: SIMD4(1, 1, 1, 0.33),
                duration: 1000, startTime: view.time, fadeInTime: 0, flags: .keepsSize,
                shader: level.media.shaders.smokePuffShader)
            services.startSound(
                sounds.jumpPadSound, at: entities[slot].lerpOrigin, entity: -1, channel: SoundChannel.voice.rawValue)
            play(try custom("*jump1.wav"), .voice)
        case .jump: play(try custom("*jump1.wav"), .voice)
        case .taunt: play(try custom("*taunt.wav"), .voice)
        case .waterTouch: play(sounds.waterInSound, .automatic)
        case .waterLeave: play(sounds.waterOutSound, .automatic)
        case .waterUnder: play(sounds.waterUnderSound, .automatic)
        case .waterClear: play(try custom("*gasp.wav"), .automatic)
        default: return false
        }
        return true
    }

    /// Smooths the local player's view up a stair, adding to a step still under way (`EV_STEP_*`).
    ///
    /// Demos, following, and turned-off prediction take no smoothing.
    ///
    /// - Parameters:
    ///   - event: The step event, whose height is 4, 8, 12 or 16 units.
    ///   - isLocal: A Boolean value that indicates whether the event is the local player's.
    private mutating func stepEvent(_ event: EntityEvent, isLocal: Bool) {
        if !isLocal { return }
        let isFollowing = view.snapshot?.player.flags.contains(.follow) ?? false
        if view.isDemoPlayback || isFollowing || variable(.noPrediction).integer != 0
            || variable(.synchronousClients).integer != 0
        {
            return
        }
        let delta = view.time - view.stepTime
        let oldStep =
            delta < Self.stepTime ? view.stepChange * Float(Self.stepTime - delta) / Float(Self.stepTime) : 0
        let step = 4 * (event.rawValue - EntityEvent.stepUp4.rawValue + 1)
        view.stepChange = min(oldStep + Float(step), Self.maximumStepChange)
        view.stepTime = view.time
    }

    /// How long the view takes to rise up a step, in milliseconds (`STEP_TIME`).
    static let stepTime: Int32 = 200

    /// The most the view can lag below the player while climbing (`MAX_STEP_CHANGE`).
    static let maximumStepChange: Float = 32
}
