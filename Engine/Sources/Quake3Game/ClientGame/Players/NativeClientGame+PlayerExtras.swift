// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Leaves a puff of smoke at a hasted player's feet every 100 milliseconds while they run
    /// (`CG_HasteTrail`, `cg_players.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    private mutating func hasteTrail(slot: Int) {
        if entities[slot].trailTime > view.time { return }
        let animation = entities[slot].player.legs.animationNumber & ~Animation.toggleBit
        if animation != Animation.legsRun.rawValue, animation != Animation.legsBack.rawValue { return }
        entities[slot].trailTime += 100
        if entities[slot].trailTime < view.time { entities[slot].trailTime = view.time }
        var origin = entities[slot].lerpOrigin
        origin.z -= 16
        let puff = smokePuff(
            at: origin, velocity: .zero, radius: 8, colour: SIMD4(1, 1, 1, 1), duration: 500, startTime: view.time,
            fadeInTime: 0, flags: [], shader: level.media.shaders.hastePuffShader)
        localEntities[puff].kind = .scaleFade
    }

    /// Draws a flag carried on a player's back, for models without the flag animations
    /// (`CG_TrailItem`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - model: The flag's model.
    private func trailItem(slot: Int, model: Int32) {
        var angles = entities[slot].lerpAngles
        angles.x = 0
        angles.z = 0
        let axis = ClientMath.axis(of: angles)
        var item = RenderEntity()
        item.origin = ClientMath.multiplyAdd(entities[slot].lerpOrigin, -16, axis.forward)
        item.origin.z += 16
        angles.y += 90
        item.axis = ClientMath.axis(of: angles)
        item.model = model
        services.addEntity(item)
    }

    /// Draws a flag on a pole held by a player whose model has the flag animations, flapping the way they
    /// move (`CG_PlayerFlag`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - skin: The flag's skin.
    ///   - torso: The player's torso.
    /// - Throws: `EngineError.drop(_:)` when the flag's animation is out of range.
    private mutating func playerFlag(slot: Int, skin: Int32, torso: RenderEntity) throws(EngineError) {
        var pole = RenderEntity()
        pole.model = level.media.models.flagPoleModel
        pole.lightingOrigin = torso.lightingOrigin
        pole.shadowPlane = torso.shadowPlane
        pole.effects = torso.effects
        positionEntity(&pole, onTag: "tag_flag", of: torso, model: torso.model)
        services.addEntity(pole)
        var flag = RenderEntity()
        flag.model = level.media.models.flagFlapModel
        flag.customSkin = skin
        flag.lightingOrigin = torso.lightingOrigin
        flag.shadowPlane = torso.shadowPlane
        flag.effects = torso.effects
        var angles = Vector3.zero
        let state = entities[slot].currentState
        let legs = state.legsAnimation & ~Animation.toggleBit
        let animation: Animation
        let isTurning: Bool
        switch legs {
        case Animation.legsIdle.rawValue, Animation.legsIdleCrouched.rawValue:
            (animation, isTurning) = (.flagStand, false)
        case Animation.legsWalk.rawValue, Animation.legsWalkCrouched.rawValue:
            (animation, isTurning) = (.flagStand, true)
        default: (animation, isTurning) = (.flagRun, true)
        }
        var player = entities[slot].player
        if isTurning {
            var direction = state.position.delta
            direction.z += 100
            direction.normalize()
            var cosine = pole.axis.up.dot(direction)
            if abs(cosine) < 0.9 {
                cosine = min(max(pole.axis.forward.dot(direction), -1), 1)
                let angle = GameMath.arcCosine(cosine)
                let degrees = angle * 180 / GameMath.pi
                angles.y = pole.axis.left.dot(direction) < 0 ? 360 - degrees : degrees
                if angles.y < 0 { angles.y += 360 }
                if angles.y > 360 { angles.y -= 360 }
                swingAngle(
                    to: angles.y, swingTolerance: 25, clampTolerance: 90, speed: 0.15, angle: &player.flag.yawAngle,
                    isSwinging: &player.flag.isYawing)
            }
        }
        angles.y = player.flag.yawAngle
        let information = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)]
        try runLerpFrame(information, frames: &player.flag, animation: animation.rawValue, speedScale: 1)
        entities[slot].player = player
        flag.oldFrame = player.flag.oldFrame
        flag.frame = player.flag.frame
        flag.backLerp = player.flag.backLerp
        flag.axis = ClientMath.axis(of: angles)
        positionRotatedEntity(&flag, onTag: "tag_flag", of: pole, model: pole.model)
        services.addEntity(flag)
    }

    /// Adds a player's powerup effects: lights, the flight sound, carried flags and the haste trail
    /// (`CG_PlayerPowerups`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - torso: The player's torso, which holds a flag.
    /// - Throws: `EngineError.drop(_:)` when a flag's animation is out of range.
    mutating func playerPowerups(slot: Int, torso: RenderEntity) throws(EngineError) {
        let state = entities[slot].currentState
        let powerups = state.powerups
        if powerups == 0 { return }
        let origin = entities[slot].lerpOrigin
        if powerups & (1 << Powerup.quad.rawValue) != 0 {
            services.addLight(at: origin, intensity: Float(200 + (random.next() & 31)), colour: Vector3(0.2, 0.2, 1))
        }
        if powerups & (1 << Powerup.flight.rawValue) != 0 {
            services.addLoopingSound(
                level.media.sounds.flightSound, entity: state.number, origin: origin, velocity: .zero, isReal: false)
        }
        let information = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)]
        let models = level.media.models
        let flags: [(Powerup, Int32, Int32, Vector3)] = [
            (.redFlag, models.redFlagFlapSkin, models.redFlagModel, Vector3(1, 0.2, 0.2)),
            (.blueFlag, models.blueFlagFlapSkin, models.blueFlagModel, Vector3(0.2, 0.2, 1)),
            (.neutralFlag, models.neutralFlagFlapSkin, models.neutralFlagModel, Vector3(1, 1, 1)),
        ]
        for (powerup, skin, model, colour) in flags where powerups & (1 << powerup.rawValue) != 0 {
            if information.hasNewAnimations {
                try playerFlag(slot: slot, skin: skin, torso: torso)
            } else {
                trailItem(slot: slot, model: model)
            }
            services.addLight(at: origin, intensity: Float(200 + (random.next() & 31)), colour: colour)
        }
        if powerups & (1 << Powerup.haste.rawValue) != 0 { hasteTrail(slot: slot) }
    }

    /// Draws an icon floating over a player's head, hidden from the player's own first-person view
    /// (`CG_PlayerFloatSprite`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - shader: The icon.
    private func playerFloatSprite(slot: Int, shader: Int32) {
        let isOwn = entities[slot].currentState.number == view.snapshot?.player.clientNumber
        var sprite = RenderEntity()
        sprite.origin = entities[slot].lerpOrigin
        sprite.origin.z += 48
        sprite.type = RenderEntityKind.sprite.rawValue
        sprite.customShader = shader
        sprite.radius = 10
        sprite.effects = isOwn && !view.isRenderingThirdPerson ? RenderFlags.thirdPerson : 0
        sprite.shaderColour = SIMD4(repeating: 255)
        services.addEntity(sprite)
    }

    /// Draws the one icon over a player's head that matters most: a lost connection, chat, an award, or a
    /// team mate's marker (`CG_PlayerSprites`, `cg_players.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    func playerSprites(slot: Int) {
        let state = entities[slot].currentState
        let flags = EntityFlags(rawValue: state.entityFlags)
        let shaders = level.media.shaders
        let icons: [(EntityFlags, Int32)] = [
            (.connectionTrouble, shaders.connectionShader), (.talking, shaders.balloonShader),
            (.impressiveAward, shaders.medalImpressive), (.excellentAward, shaders.medalExcellent),
            (.gauntletAward, shaders.medalGauntlet), (.defendAward, shaders.medalDefend),
            (.assistAward, shaders.medalAssist), (.captureAward, shaders.medalCapture),
        ]
        if let icon = icons.first(where: { flags.contains($0.0) }) {
            playerFloatSprite(slot: slot, shader: icon.1)
            return
        }
        let team = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)].team
        if !flags.contains(.dead), view.snapshot?.player[.team] == team, level.gameType >= GameType.team.rawValue,
            variable(.drawFriend).integer != 0
        {
            playerFloatSprite(slot: slot, shader: shaders.friendShader)
        }
    }

    /// Returns the height of the ground under a player for the renderer's flat shadow, after marking a blob
    /// shadow there when `cg_shadows` is 1 (`CG_PlayerShadow`, `cg_players.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Returns: Whether there is a shadow, and the shadow plane's height, 0 for none.
    /// - Throws: `EngineError` when the trace or the mark fail.
    mutating func playerShadow(slot: Int) throws(EngineError) -> (hasShadow: Bool, plane: Float) {
        let shadows = variable(.shadows).integer
        if shadows == 0 { return (false, 0) }
        if entities[slot].currentState.powerups & (1 << Powerup.invisibility.rawValue) != 0 { return (false, 0) }
        let origin = entities[slot].lerpOrigin
        var end = origin
        end.z -= Self.shadowDistance
        let trace = try services.trace(
            from: origin, to: end, box: Bounds(minimum: Vector3(-15, -15, 0), maximum: Vector3(15, 15, 2)), model: 0,
            mask: ContentFlags.playerSolid, placement: nil)
        if trace.fraction == 1 || trace.startsInSolid || trace.isAllSolid { return (false, 0) }
        let plane = trace.endPosition.z + 1
        if shadows != 1 { return (true, plane) }
        let alpha = 1 - trace.fraction
        try impactMark(
            shader: level.media.shaders.shadowMarkShader, origin: trace.endPosition,
            direction: trace.plane?.normal ?? .zero, orientation: entities[slot].player.legs.yawAngle,
            colour: SIMD4(alpha, alpha, alpha, 1), isAlphaFade: false, radius: 24, isTemporary: true)
        return (true, plane)
    }

    /// How far below a player a shadow is looked for (`SHADOW_DISTANCE`).
    static let shadowDistance: Float = 128
}
