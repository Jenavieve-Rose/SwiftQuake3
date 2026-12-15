// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws an entity with a model and nothing else (`CG_General`, `cg_ents.c`).
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    func addGeneral(slot: Int) {
        let entity = entities[slot]
        let state = entity.currentState
        if state.modelIndex == 0 { return }
        var model = RenderEntity()
        model.frame = state.frame
        model.oldFrame = model.frame
        model.origin = entity.lerpOrigin
        model.oldOrigin = entity.lerpOrigin
        model.model = Self.handle(level.gameModels, state.modelIndex)
        if state.number == view.snapshot?.player.clientNumber { model.effects |= RenderFlags.thirdPerson }
        model.axis = ClientMath.axis(of: entity.lerpAngles)
        services.addEntity(model)
    }

    /// Plays a speaker's sound when its wait runs out, if it repeats (`CG_Speaker`, `cg_ents.c`).
    ///
    /// The entity's client number holds the random part of the wait and its frame the fixed part, both in
    /// tenths of a second.
    ///
    /// - Parameter slot: The speaker's slot in ``entities``.
    mutating func addSpeaker(slot: Int) {
        let state = entities[slot].currentState
        if state.clientNumber == 0 || view.time < entities[slot].miscTime { return }
        services.startSound(
            Self.handle(level.gameSounds, state.eventParameter), at: nil, entity: state.number,
            channel: SoundChannel.item.rawValue)
        let wait = Float(view.time + state.frame * 100) + Float(state.clientNumber * 100) * random.signedFraction()
        entities[slot].miscTime = Int32(truncating: wait)
    }

    /// Draws an item bobbing and spinning, growing in when it respawns, or as a flat icon when
    /// `cg_simpleItems` is on (`CG_Item`, `cg_ents.c`).
    ///
    /// - Parameter slot: The item's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when the entity names no item.
    mutating func addItem(slot: Int) throws(EngineError) {
        let state = entities[slot].currentState
        guard GameItem.all.indices.contains(Int(state.modelIndex)), state.modelIndex >= 0 else {
            throw error("Bad item index %i on entity", .integer(state.modelIndex))
        }
        if state.modelIndex == 0 || EntityFlags(rawValue: state.entityFlags).contains(.hidden) { return }
        let index = Int(state.modelIndex)
        let item = GameItem.all[index]
        let isSimple = variable(.simpleItems).integer != 0
        if isSimple, item.kind != .team {
            var sprite = RenderEntity()
            sprite.type = RenderEntityKind.sprite.rawValue
            sprite.origin = entities[slot].lerpOrigin
            sprite.radius = 14
            sprite.customShader = items[index].icon
            sprite.shaderColour = SIMD4(repeating: 255)
            services.addEntity(sprite)
            return
        }
        let scale = Float(0.005) + Float(state.number) * Float(0.00001)
        entities[slot].lerpOrigin.z += 4 + GameMath.cosine(Float(view.time + 1000) * scale) * 4
        var model = RenderEntity()
        if item.kind == .health {
            entities[slot].lerpAngles = view.autoAnglesFast
            model.axis = view.autoAxisFast
        } else {
            entities[slot].lerpAngles = view.autoAngles
            model.axis = view.autoAxis
        }
        if item.kind == .weapon {
            let midpoint = weapons[Int(item.tag) & (Self.weaponCount - 1)].weaponMidpoint
            entities[slot].lerpOrigin -= Self.rotated(midpoint, by: model.axis)
            entities[slot].lerpOrigin.z += 8
        }
        model.model = items[index].models[0]
        model.origin = entities[slot].lerpOrigin
        model.oldOrigin = entities[slot].lerpOrigin
        let age = view.time - entities[slot].miscTime
        var fraction: Float = 1
        if age >= 0, age < Self.itemScaleUpTime {
            fraction = Float(age) / Float(Self.itemScaleUpTime)
            model.axis = ClientMath.scaled(model.axis, by: fraction)
            model.hasUnnormalisedAxes = 1
        }
        if item.kind == .weapon || item.kind == .armour { model.effects |= RenderFlags.minimumLight }
        if item.kind == .weapon {
            model.axis = ClientMath.scaled(model.axis, by: 1.5)
            model.hasUnnormalisedAxes = 1
        }
        services.addEntity(model)
        if isSimple || (item.kind != .health && item.kind != .powerup) { return }
        model.model = items[index].models[1]
        if model.model == 0 { return }
        var spin = Vector3.zero
        if item.kind == .powerup {
            model.origin.z += 12
            spin.y = Float((view.time & 1023) * 360) / -1024
        }
        model.axis = ClientMath.axis(of: spin)
        if fraction != 1 {
            model.axis = ClientMath.scaled(model.axis, by: fraction)
            model.hasUnnormalisedAxes = 1
        }
        services.addEntity(model)
    }

    /// Draws a missile with its trail, light and sound, pointing along its flight
    /// (`CG_Missile`, `cg_ents.c`).
    ///
    /// - Parameter slot: The missile's slot in ``entities``.
    /// - Throws: `EngineError` when a trail's point contents can't be read.
    mutating func addMissile(slot: Int) throws(EngineError) {
        if entities[slot].currentState.weapon > Weapon.count { entities[slot].currentState.weapon = 0 }
        let state = entities[slot].currentState
        let weapon = weapons[Int(state.weapon) & (Self.weaponCount - 1)]
        entities[slot].lerpAngles = state.angles
        try missileTrail(slot: slot, weapon: weapon)
        let origin = entities[slot].lerpOrigin
        if weapon.missileLight != 0 {
            services.addLight(at: origin, intensity: weapon.missileLight, colour: weapon.missileLightColour)
        }
        if weapon.missileSound != 0 {
            services.addLoopingSound(
                weapon.missileSound, entity: state.number, origin: origin,
                velocity: state.position.velocity(at: view.time), isReal: false)
        }
        var model = RenderEntity()
        model.origin = origin
        model.oldOrigin = origin
        if state.weapon == Weapon.plasmaGun.rawValue {
            model.type = RenderEntityKind.sprite.rawValue
            model.radius = 16
            model.rotation = 0
            model.customShader = level.media.shaders.plasmaBallShader
            services.addEntity(model)
            return
        }
        model.skinNumber = view.clientFrame & 1
        model.model = weapon.missileModel
        model.effects = weapon.missileRenderEffects | RenderFlags.noShadow
        var forward = state.position.delta.normalized
        if state.position.delta.length == 0 { forward.z = 1 }
        let turn = state.position.motion != .stationary ? Float(view.time / 4) : Float(state.time)
        model.axis = Self.axis(turnedAround: forward, by: turn)
        addWithPowerups(model, state: state, team: Team.free.rawValue)
    }

    /// Draws a grappling hook and its beam (`CG_Grapple`, `cg_ents.c`).
    ///
    /// - Parameter slot: The hook's slot in ``entities``.
    mutating func addGrapple(slot: Int) {
        if entities[slot].currentState.weapon > Weapon.count { entities[slot].currentState.weapon = 0 }
        let state = entities[slot].currentState
        let weapon = weapons[Int(state.weapon) & (Self.weaponCount - 1)]
        entities[slot].lerpAngles = state.angles
        grappleTrail(slot: slot)
        var model = RenderEntity()
        model.origin = entities[slot].lerpOrigin
        model.oldOrigin = entities[slot].lerpOrigin
        model.skinNumber = view.clientFrame & 1
        model.model = weapon.missileModel
        model.effects = weapon.missileRenderEffects | RenderFlags.noShadow
        model.axis.forward = state.position.delta.normalized
        if state.position.delta.length == 0 { model.axis.forward.z = 1 }
        services.addEntity(model)
    }

    /// Draws a door, platform or other mover, and its second model if it has one (`CG_Mover`, `cg_ents.c`).
    ///
    /// - Parameter slot: The mover's slot in ``entities``.
    func addMover(slot: Int) {
        let entity = entities[slot]
        let state = entity.currentState
        var model = RenderEntity()
        model.origin = entity.lerpOrigin
        model.oldOrigin = entity.lerpOrigin
        model.axis = ClientMath.axis(of: entity.lerpAngles)
        model.effects = RenderFlags.noShadow
        model.skinNumber = (view.time >> 6) & 1
        model.model =
            state.solid == Self.brushModelSolid
            ? Self.handle(level.inlineDrawModels, state.modelIndex) : Self.handle(level.gameModels, state.modelIndex)
        services.addEntity(model)
        if state.modelIndex2 != 0 {
            model.skinNumber = 0
            model.model = Self.handle(level.gameModels, state.modelIndex2)
            services.addEntity(model)
        }
    }

    /// Draws a beam between two points (`CG_Beam`, `cg_ents.c`).
    ///
    /// - Parameter slot: The beam's slot in ``entities``.
    func addBeam(slot: Int) {
        let state = entities[slot].currentState
        var beam = RenderEntity()
        beam.origin = state.position.base
        beam.oldOrigin = state.origin2
        beam.axis = .identity
        beam.type = RenderEntityKind.beam.rawValue
        beam.effects = RenderFlags.noShadow
        services.addEntity(beam)
    }

    /// Draws a portal surface, which shows the view from its camera (`CG_Portal`, `cg_ents.c`).
    ///
    /// The event parameter holds the surface's facing as a byte direction; the client number holds the
    /// camera's roll in 256ths of a turn.
    ///
    /// - Parameter slot: The portal's slot in ``entities``.
    func addPortal(slot: Int) {
        let state = entities[slot].currentState
        var portal = RenderEntity()
        portal.origin = entities[slot].lerpOrigin
        portal.oldOrigin = state.origin2
        let forward = ByteDirection.vector(at: Int(state.eventParameter))
        let left = Vector3.zero - ClientMath.perpendicular(to: forward)
        portal.axis = Axis(forward: forward, left: left, up: forward.cross(left))
        portal.type = RenderEntityKind.portalSurface.rawValue
        portal.oldFrame = state.powerups
        portal.frame = state.frame
        portal.skinNumber = Int32(truncating: Float(state.clientNumber) / 256 * 360)
        services.addEntity(portal)
    }

    /// Draws a flag's base in capture the flag (`CG_TeamBase`, `cg_ents.c`).
    ///
    /// - Parameter slot: The base's slot in ``entities``.
    func addTeamBase(slot: Int) {
        guard level.gameType == GameType.captureTheFlag.rawValue else { return }
        let entity = entities[slot]
        var model = RenderEntity()
        model.type = RenderEntityKind.model.rawValue
        model.lightingOrigin = entity.lerpOrigin
        model.origin = entity.lerpOrigin
        model.axis = ClientMath.axis(of: entity.currentState.angles)
        let models = level.media.models
        switch entity.currentState.modelIndex {
        case Team.red.rawValue: model.model = models.redFlagBaseModel
        case Team.blue.rawValue: model.model = models.blueFlagBaseModel
        default: model.model = models.neutralFlagBaseModel
        }
        services.addEntity(model)
    }

    /// How long an item takes to grow in when it respawns, in milliseconds (`ITEM_SCALEUP_TIME`).
    static let itemScaleUpTime: Int32 = 1000
}
