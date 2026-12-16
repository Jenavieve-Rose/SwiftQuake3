// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Drawing a menu's player model as its own small scene (`UI_DrawPlayer`, `ui_players.c`).
extension NativeUserInterface {
    /// Draws a player model in a box of the layout: legs, torso, head, weapon, barrel and flash, lit by two
    /// accent lights (`UI_DrawPlayer`).
    ///
    /// Nothing is drawn until the model's three parts and its first animation are loaded. A pending weapon is
    /// taken once its time comes, with the weapon change sound.
    ///
    /// ```swift
    /// try drawPlayer(x: 400, y: 100, width: 220, height: 280, player: &player, time: realTime / 2)
    /// ```
    ///
    /// - Parameters:
    ///   - x: The box's left, in the layout.
    ///   - y: The box's top.
    ///   - width: The box's width.
    ///   - height: The box's height.
    ///   - player: The player model.
    ///   - time: The model's time, in milliseconds.
    /// - Throws: `EngineError` when the sound system or an animation fails.
    mutating func drawPlayer(
        x: Float, y: Float, width: Float, height: Float, player: inout PlayerModel, time: Int32
    ) throws(EngineError) {
        guard player.legsModel != 0, player.torsoModel != 0, player.headModel != 0,
            player.animations.first?.frameCount ?? 0 != 0
        else { return }
        playerTime = time
        if player.pendingWeapon != -1, playerTime > player.weaponTimer {
            player.weapon = player.pendingWeapon
            player.lastWeapon = player.pendingWeapon
            player.pendingWeapon = -1
            player.weaponTimer = 0
            if player.currentWeapon != player.weapon {
                try services.startLocalSound(media.weaponChangeSound, channel: Self.localChannel)
            }
        }
        var box = adjustFrom640(x: x, y: y, width: width, height: height)
        box.y -= jumpHeight
        var scene = RenderView()
        scene.flags = RenderViewFlags.noWorldModel
        scene.axis = .identity
        scene.x = Int32(truncating: box.x)
        scene.y = Int32(truncating: box.y)
        scene.width = Int32(truncating: box.width)
        scene.height = Int32(truncating: box.height)
        scene.horizontalFieldOfView = Float(Int32(truncating: Float(scene.width) / 640 * 90))
        let distance = Float(scene.width) / GameMath.tangent(scene.horizontalFieldOfView / 360 * GameMath.pi)
        scene.verticalFieldOfView = GameMath.arcTangent(Float(scene.height), distance)
        scene.verticalFieldOfView *= Float(360 / Double.pi)
        let minimum = Vector3(-16, -16, -24)
        let maximum = Vector3(16, 16, 32)
        let length = Float(0.7) * (maximum.z - minimum.z)
        var origin = Vector3(
            length / GameMath.tangent(scene.horizontalFieldOfView * GameMath.pi / 180 * 0.5),
            0.5 * (minimum.y + maximum.y), -0.5 * (minimum.z + maximum.z))
        scene.time = playerTime
        services.clearScene()
        let axes = playerAxes(&player)
        try animatePlayer(&player)
        let effects = RenderFlags.lightingOrigin | RenderFlags.noShadow
        var legs = RenderEntity()
        legs.axis = axes.legs
        legs.oldFrame = player.legs.oldFrame
        legs.frame = player.legs.frame
        legs.backLerp = player.legs.backLerp
        legs.model = player.legsModel
        legs.customSkin = player.legsSkin
        legs.origin = origin
        legs.lightingOrigin = origin
        legs.effects = effects
        legs.oldOrigin = legs.origin
        services.addEntity(legs)
        var torso = RenderEntity()
        torso.axis = axes.torso
        torso.oldFrame = player.torso.oldFrame
        torso.frame = player.torso.frame
        torso.backLerp = player.torso.backLerp
        torso.model = player.torsoModel
        torso.customSkin = player.torsoSkin
        torso.lightingOrigin = origin
        positionRotatedEntity(&torso, onTag: "tag_torso", of: legs, model: player.legsModel)
        torso.effects = effects
        services.addEntity(torso)
        var head = RenderEntity()
        head.axis = axes.head
        head.model = player.headModel
        head.customSkin = player.headSkin
        head.lightingOrigin = origin
        positionRotatedEntity(&head, onTag: "tag_head", of: torso, model: player.torsoModel)
        head.effects = effects
        services.addEntity(head)
        drawWeapon(&player, torso: torso, origin: origin, effects: effects)
        if player.isChatting {
            var sprite = RenderEntity()
            sprite.origin = origin
            sprite.origin.z += 48
            sprite.type = RenderEntityKind.sprite.rawValue
            sprite.customShader = services.registerShaderWithoutMipmaps("sprites/balloon3")
            sprite.radius = 10
            services.addEntity(sprite)
        }
        origin += Vector3(-100, 100, 100)
        services.addLight(at: origin, intensity: 500, colour: Vector3(1, 1, 1))
        origin += Vector3(-100, -100, -100)
        services.addLight(at: origin, intensity: 500, colour: Vector3(1, 0, 0))
        services.renderScene(scene)
    }

    /// Adds the player model's weapon, its spinning barrel and its muzzle flash with the flash's light
    /// (the weapon part of `UI_DrawPlayer`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - torso: The torso, whose `tag_weapon` holds the gun.
    ///   - origin: The model's place, which lights it.
    ///   - effects: The render flags of every part.
    private mutating func drawWeapon(
        _ player: inout PlayerModel, torso: RenderEntity, origin: Vector3, effects: Int32
    ) {
        var gun = RenderEntity()
        if player.currentWeapon != Weapon.none.rawValue {
            gun.model = player.weaponModel
            gun.lightingOrigin = origin
            positionEntity(&gun, onTag: "tag_weapon", of: torso, model: player.torsoModel)
            gun.effects = effects
            services.addEntity(gun)
        }
        let spinning: [Weapon] = [.machineGun, .gauntlet, .bfg]
        if spinning.map(\.rawValue).contains(player.realWeapon) {
            var barrel = RenderEntity()
            barrel.lightingOrigin = origin
            barrel.effects = effects
            barrel.model = player.barrelModel
            var angles = Vector3(0, 0, machineGunSpinAngle(&player))
            if player.realWeapon == Weapon.gauntlet.rawValue || player.realWeapon == Weapon.bfg.rawValue {
                angles.x = angles.z
                angles.z = 0
            }
            barrel.axis = ClientMath.axis(of: angles)
            positionRotatedEntity(&barrel, onTag: "tag_barrel", of: gun, model: player.weaponModel)
            services.addEntity(barrel)
        }
        if playerTime <= player.muzzleFlashTime {
            // id's flash is left unset without a flash model, so its light would be at an undefined place;
            // here it is at the origin.
            var flash = RenderEntity()
            if player.flashModel != 0 {
                flash.model = player.flashModel
                flash.lightingOrigin = origin
                positionEntity(&flash, onTag: "tag_flash", of: gun, model: player.weaponModel)
                flash.effects = effects
                services.addEntity(flash)
            }
            if player.flashLightColour != Vector3() {
                let intensity = Float(200 + (random.next() & 31))
                services.addLight(at: flash.origin, intensity: intensity, colour: player.flashLightColour)
            }
        }
    }

    /// Returns where a tag of a model is between its parent's frames, at the origin and unturned when it is
    /// missing (`trap_CM_LerpTag`).
    ///
    /// - Parameters:
    ///   - parent: The entity drawn with the model.
    ///   - model: The model that holds the tag.
    ///   - name: The tag's name.
    /// - Returns: The tag's place in the parent's frame.
    private func lerpedTag(_ parent: RenderEntity, model: Int32, named name: String) -> TagOrientation {
        services.interpolateTag(
            of: model, from: parent.oldFrame, to: parent.frame, fraction: 1 - parent.backLerp, named: name)
            ?? .none
    }

    /// Returns a tag's origin in the scene: the parent's origin moved along each of its axes.
    ///
    /// - Parameters:
    ///   - tag: The tag's place in the parent's frame.
    ///   - parent: The parent.
    /// - Returns: The origin.
    private static func tagOrigin(_ tag: TagOrientation, parent: RenderEntity) -> Vector3 {
        var origin = parent.origin
        for index in 0..<3 {
            origin = ClientMath.multiplyAdd(origin, tag.origin[index], ClientMath.row(parent.axis, index))
        }
        return origin
    }

    /// Places an entity on a tag of its parent's model, facing the tag's way (`UI_PositionEntityOnTag`).
    ///
    /// - Parameters:
    ///   - entity: The entity; its origin, axis and back-lerp are set.
    ///   - name: The tag's name.
    ///   - parent: The parent.
    ///   - model: The parent's model.
    private func positionEntity(_ entity: inout RenderEntity, onTag name: String, of parent: RenderEntity, model: Int32)
    {
        let tag = lerpedTag(parent, model: model, named: name)
        entity.origin = Self.tagOrigin(tag, parent: parent)
        entity.axis = ClientMath.multiply(tag.axis, parent.axis)
        entity.backLerp = parent.backLerp
    }

    /// Places an entity on a tag of its parent's model, keeping its own turn (`UI_PositionRotatedEntityOnTag`).
    ///
    /// Unlike the cgame's, the entity's turn is applied to the parent first and the tag last, as id's menu code
    /// multiplies them.
    ///
    /// - Parameters:
    ///   - entity: The entity, whose axis holds its own turn.
    ///   - name: The tag's name.
    ///   - parent: The parent.
    ///   - model: The parent's model.
    private func positionRotatedEntity(
        _ entity: inout RenderEntity, onTag name: String, of parent: RenderEntity, model: Int32
    ) {
        let tag = lerpedTag(parent, model: model, named: name)
        entity.origin = Self.tagOrigin(tag, parent: parent)
        entity.axis = ClientMath.multiply(tag.axis, ClientMath.multiply(entity.axis, parent.axis))
    }
}
