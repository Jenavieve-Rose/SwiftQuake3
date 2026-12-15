// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws a player: legs, torso and head on each other's tags, the weapon, powerups, icons, shadow and
    /// splash (`CG_Player`, `cg_players.c`).
    ///
    /// The local player is drawn only in mirrors and portals unless the view is in the third person.
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when the entity's client number is out of range, or `EngineError`
    ///   from an animation, trace or weapon.
    mutating func addPlayer(slot: Int) throws(EngineError) {
        let state = entities[slot].currentState
        let client = state.clientNumber
        guard client >= 0, client < Int32(Self.clientCount) else { throw error("Bad clientNum on player entity") }
        let information = level.clients[Int(client)]
        if !information.isValid { return }
        var effects: Int32 = 0
        if state.number == view.snapshot?.player.clientNumber {
            if !view.isRenderingThirdPerson {
                effects = RenderFlags.thirdPerson
            } else if variable(.cameraMode).integer != 0 {
                return
            }
        }
        let axes = try playerAngles(slot: slot)
        var legs = RenderEntity()
        var torso = RenderEntity()
        var head = RenderEntity()
        legs.axis = axes.legs
        torso.axis = axes.torso
        head.axis = axes.head
        try runPlayerAnimation(slot: slot)
        if variable(.noPlayerAnimations).integer == 0 {
            let player = entities[slot].player
            (legs.oldFrame, legs.frame, legs.backLerp) = (player.legs.oldFrame, player.legs.frame, player.legs.backLerp)
            (torso.oldFrame, torso.frame, torso.backLerp) =
                (player.torso.oldFrame, player.torso.frame, player.torso.backLerp)
        }
        playerSprites(slot: slot)
        let shadow = try playerShadow(slot: slot)
        try playerSplash(slot: slot)
        if variable(.shadows).integer == 3, shadow.hasShadow { effects |= RenderFlags.shadowPlane }
        effects |= RenderFlags.lightingOrigin
        let origin = entities[slot].lerpOrigin
        legs.model = information.legsModel
        legs.customSkin = information.legsSkin
        legs.origin = origin
        legs.lightingOrigin = origin
        legs.shadowPlane = shadow.plane
        legs.effects = effects
        legs.oldOrigin = legs.origin
        addWithPowerups(legs, state: state, team: information.team)
        if legs.model == 0 { return }
        torso.model = information.torsoModel
        if torso.model == 0 { return }
        torso.customSkin = information.torsoSkin
        torso.lightingOrigin = origin
        positionRotatedEntity(&torso, onTag: "tag_torso", of: legs, model: information.legsModel)
        torso.shadowPlane = shadow.plane
        torso.effects = effects
        addWithPowerups(torso, state: state, team: information.team)
        head.model = information.headModel
        if head.model == 0 { return }
        head.customSkin = information.headSkin
        head.lightingOrigin = origin
        positionRotatedEntity(&head, onTag: "tag_head", of: torso, model: information.torsoModel)
        head.shadowPlane = shadow.plane
        head.effects = effects
        addWithPowerups(head, state: state, team: information.team)
        try addPlayerWeapon(parent: torso, isViewWeapon: false, slot: slot, team: information.team)
        try playerPowerups(slot: slot, torso: torso)
    }

    /// Draws a model, then again with each powerup's shell, or with the invisibility shader alone
    /// (`CG_AddRefEntityWithPowerups`, `cg_players.c`).
    ///
    /// Regeneration's shell blinks on for a tenth of each second.
    ///
    /// - Parameters:
    ///   - model: The model to draw.
    ///   - state: The entity whose powerups apply.
    ///   - team: The entity's team; red players get the red quad shell.
    func addWithPowerups(_ model: RenderEntity, state: EntityState, team: Int32) {
        var model = model
        let shaders = level.media.shaders
        if state.powerups & (1 << Powerup.invisibility.rawValue) != 0 {
            model.customShader = shaders.invisibilityShader
            services.addEntity(model)
            return
        }
        services.addEntity(model)
        if state.powerups & (1 << Powerup.quad.rawValue) != 0 {
            model.customShader = team == Team.red.rawValue ? shaders.redQuadShader : shaders.quadShader
            services.addEntity(model)
        }
        if state.powerups & (1 << Powerup.regeneration.rawValue) != 0, (view.time / 100) % 10 == 1 {
            model.customShader = shaders.regenShader
            services.addEntity(model)
        }
        if state.powerups & (1 << Powerup.battleSuit.rawValue) != 0 {
            model.customShader = shaders.battleSuitShader
            services.addEntity(model)
        }
    }

    /// Draws a ring of ripples where a player wades, if shadows are on (`CG_PlayerSplash`, `cg_players.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Throws: `EngineError` when no map is loaded.
    private func playerSplash(slot: Int) throws(EngineError) {
        if variable(.shadows).integer == 0 { return }
        let liquid: ContentFlags = [.water, .slime, .lava]
        var end = entities[slot].lerpOrigin
        end.z -= 24
        if try services.pointContents(end, model: 0).isDisjoint(with: liquid) { return }
        var start = entities[slot].lerpOrigin
        start.z += 32
        if !(try services.pointContents(start, model: 0)).isDisjoint(with: liquid.union(.solid)) { return }
        let trace = try services.trace(
            from: start, to: end, box: Bounds(minimum: .zero, maximum: .zero), model: 0, mask: liquid, placement: nil)
        if trace.fraction == 1 { return }
        let surface = trace.endPosition
        let white = SIMD4<UInt8>(repeating: 255)
        let corners: [(Float, Float, SIMD2<Float>)] = [
            (-32, -32, SIMD2(0, 0)), (-32, 32, SIMD2(0, 1)), (32, 32, SIMD2(1, 1)), (32, -32, SIMD2(1, 0)),
        ]
        let vertices = corners.map { corner in
            PolygonVertex(
                position: Vector3(surface.x + corner.0, surface.y + corner.1, surface.z), textureCoordinates: corner.2,
                colour: white)
        }
        services.addPolygons(shader: level.media.shaders.wakeMarkShader, vertexCount: 4, vertices: vertices, count: 1)
    }

    /// Resets a player's frame state and swing after a teleport or a new snapshot entity
    /// (`CG_ResetPlayerEntity`, `cg_players.c`).
    ///
    /// The animations are cleared and then wiped, as id wipes them after clearing, so the next frame starts
    /// them again.
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when an animation's number is out of range.
    mutating func resetPlayerEntity(_ slot: Int) throws(EngineError) {
        entities[slot].errorTime = -99999
        entities[slot].isExtrapolated = false
        let state = entities[slot].currentState
        let information = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)]
        var player = entities[slot].player
        try clearLerpFrame(information, frames: &player.legs, animation: state.legsAnimation)
        try clearLerpFrame(information, frames: &player.torso, animation: state.torsoAnimation)
        entities[slot].lerpOrigin = state.position.position(at: view.time)
        entities[slot].lerpAngles = state.rotation.position(at: view.time)
        entities[slot].rawOrigin = entities[slot].lerpOrigin
        entities[slot].rawAngles = entities[slot].lerpAngles
        player.legs = LerpFrame()
        player.legs.yawAngle = entities[slot].rawAngles.y
        player.torso = LerpFrame()
        player.torso.yawAngle = entities[slot].rawAngles.y
        player.torso.pitchAngle = entities[slot].rawAngles.x
        entities[slot].player = player
        if variable(.debugPosition).integer != 0 {
            print(
                "%i ResetPlayerEntity yaw=%i\n", .integer(state.number),
                .integer(Int32(bitPattern: player.torso.yawAngle.bitPattern)))
        }
    }
}
