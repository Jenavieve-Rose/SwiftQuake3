// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Adds every entity of the snapshot to the scene, the predicted player first
    /// (`CG_AddPacketEntities`, `cg_ents.c`).
    ///
    /// It sets the frame's interpolation between snapshots and the turn of spinning items, then writes the
    /// predicted player state into the predicted entity.
    ///
    /// ```swift
    /// try addPacketEntities()
    /// ```
    ///
    /// - Throws: `EngineError.drop(_:)` when an entity has an unknown type, or `EngineError` from a trace.
    mutating func addPacketEntities() throws(EngineError) {
        guard let snapshot = view.snapshot else { return }
        if let next = view.nextSnapshot {
            let delta = next.serverTime - snapshot.serverTime
            view.frameInterpolation = delta == 0 ? 0 : Float(view.time - snapshot.serverTime) / Float(delta)
        } else {
            view.frameInterpolation = 0
        }
        view.autoAngles = Vector3(0, Float((view.time & 2047) * 360) / 2048, 0)
        view.autoAnglesFast = Vector3(0, Float((view.time & 1023) * 360) / 1024, 0)
        view.autoAxis = ClientMath.axis(of: view.autoAngles)
        view.autoAxisFast = ClientMath.axis(of: view.autoAnglesFast)
        view.predictedPlayerState.write(into: &entities[Self.predictedSlot].currentState, snapping: false)
        try addEntity(slot: Self.predictedSlot)
        calculateLerpPositions(slot: Int(snapshot.player.clientNumber) & (Self.entityCount - 1))
        for state in snapshot.entities {
            try addEntity(slot: Int(state.number) & (Self.entityCount - 1))
        }
    }

    /// Places an entity for this frame, plays its sounds and lights, and draws it by its type
    /// (`CG_AddCEntity`, `cg_ents.c`).
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when the type is unknown.
    private mutating func addEntity(slot: Int) throws(EngineError) {
        let type = entities[slot].currentState.entityType
        if type >= Self.firstEventType { return }
        calculateLerpPositions(slot: slot)
        entityEffects(slot: slot)
        switch EntityType(rawValue: type) {
        case .invisible, .pushTrigger, .teleportTrigger: break
        case .general: addGeneral(slot: slot)
        case .player: try addPlayer(slot: slot)
        case .item: try addItem(slot: slot)
        case .missile: try addMissile(slot: slot)
        case .mover: addMover(slot: slot)
        case .beam: addBeam(slot: slot)
        case .portal: addPortal(slot: slot)
        case .speaker: addSpeaker(slot: slot)
        case .grapple: addGrapple(slot: slot)
        case .team: addTeamBase(slot: slot)
        case .events, nil: throw error("Bad entity type: %i\n", .integer(type))
        }
    }

    /// Plays an entity's looping sound and adds its constant light (`CG_EntityEffects`, `cg_ents.c`).
    ///
    /// The light packs red, green and blue in its low three bytes and a quarter of its intensity in the
    /// top byte.
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    private func entityEffects(slot: Int) {
        setEntitySoundPosition(slot: slot)
        let entity = entities[slot]
        let state = entity.currentState
        if state.loopSound != 0 {
            services.addLoopingSound(
                Self.handle(level.gameSounds, state.loopSound), entity: state.number, origin: entity.lerpOrigin,
                velocity: .zero, isReal: state.entityType == EntityType.speaker.rawValue)
        }
        let light = state.constantLight
        if light != 0 {
            let red = Float(light & 255)
            let green = Float((light >> 8) & 255)
            let blue = Float((light >> 16) & 255)
            let intensity = Float(((light >> 24) & 255) * 4)
            services.addLight(at: entity.lerpOrigin, intensity: intensity, colour: Vector3(red, green, blue))
        }
    }

    /// Sets an entity's origin and angles for this frame, between snapshots or along its path
    /// (`CG_CalcEntityLerpPositions`, `cg_ents.c`).
    ///
    /// Players are interpolated unless `cg_smoothClients` is on. Anything riding a mover is carried with it,
    /// except the predicted player, whose prediction already did.
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    mutating func calculateLerpPositions(slot: Int) {
        if variable(.smoothClients).integer == 0, entities[slot].currentState.number < Int32(Self.clientCount) {
            entities[slot].currentState.position.motion = .interpolate
            entities[slot].nextState.position.motion = .interpolate
        }
        let entity = entities[slot]
        let motion = entity.currentState.position.motion
        if entity.isInterpolated,
            motion == .interpolate || (motion == .linearStop && entity.currentState.number < Int32(Self.clientCount)),
            let snapshot = view.snapshot, let next = view.nextSnapshot
        {
            interpolatePosition(slot: slot, from: snapshot.serverTime, to: next.serverTime)
            return
        }
        entities[slot].lerpOrigin = entity.currentState.position.position(at: view.time)
        entities[slot].lerpAngles = entity.currentState.rotation.position(at: view.time)
        if slot != Self.predictedSlot, let snapshot = view.snapshot {
            entities[slot].lerpOrigin = adjustedForMover(
                entities[slot].lerpOrigin, mover: entity.currentState.groundEntity, from: snapshot.serverTime,
                to: view.time)
        }
    }

    /// Sets an entity's origin and angles between where the two snapshots put it
    /// (`CG_InterpolateEntityPosition`, `cg_ents.c`).
    ///
    /// - Parameters:
    ///   - slot: The entity's slot in ``entities``.
    ///   - currentTime: The current snapshot's server time.
    ///   - nextTime: The next snapshot's server time.
    /// - Returns: The origin and angles between the two snapshots.
    private func interpolatePositionValues(
        slot: Int, from currentTime: Int32, to nextTime: Int32
    ) -> (origin: Vector3, angles: Vector3) {
        let fraction = view.frameInterpolation
        let entity = entities[slot]
        let current = entity.currentState.position.position(at: currentTime)
        let next = entity.nextState.position.position(at: nextTime)
        let origin = current + fraction * (next - current)
        let currentAngles = entity.currentState.rotation.position(at: currentTime)
        let nextAngles = entity.nextState.rotation.position(at: nextTime)
        var angles = Vector3.zero
        for index in 0..<3 {
            angles[index] = ClientMath.lerpAngle(from: currentAngles[index], to: nextAngles[index], fraction: fraction)
        }
        return (origin, angles)
    }

    /// Stores an entity's interpolated origin and angles.
    ///
    /// - Parameters:
    ///   - slot: The entity's slot in ``entities``.
    ///   - currentTime: The current snapshot's server time.
    ///   - nextTime: The next snapshot's server time.
    private mutating func interpolatePosition(slot: Int, from currentTime: Int32, to nextTime: Int32) {
        let values = interpolatePositionValues(slot: slot, from: currentTime, to: nextTime)
        entities[slot].lerpOrigin = values.origin
        entities[slot].lerpAngles = values.angles
    }

    /// The first entity type that is an event, not drawn (`ET_EVENTS`).
    static let firstEventType: Int32 = 13
}
