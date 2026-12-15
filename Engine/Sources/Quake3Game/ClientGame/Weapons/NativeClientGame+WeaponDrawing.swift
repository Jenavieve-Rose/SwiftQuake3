// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the weapon a player holds, its spinning barrel and its flash, and plays its humming sound
    /// (`CG_AddPlayerWeapon`, `cg_weapons.c`).
    ///
    /// ```swift
    /// try addPlayerWeapon(parent: torso, isViewWeapon: false, slot: slot, team: information.team)
    /// ```
    ///
    /// - Parameters:
    ///   - parent: The torso, or the hands in the player's own view.
    ///   - isViewWeapon: A Boolean value that indicates whether this is the player's own view weapon, which
    ///     id marks by passing the player state.
    ///   - slot: The player's slot in ``entities``.
    ///   - team: The player's team; unused in baseq3, as in id.
    /// - Throws: `EngineError` when a weapon's media or a trace fail.
    mutating func addPlayerWeapon(parent: RenderEntity, isViewWeapon: Bool, slot: Int, team: Int32) throws(EngineError)
    {
        let state = entities[slot].currentState
        try registerWeapon(state.weapon)
        let weapon = weapons[Int(state.weapon) & (Self.weaponCount - 1)]
        var gun = RenderEntity()
        gun.lightingOrigin = parent.lightingOrigin
        gun.shadowPlane = parent.shadowPlane
        gun.effects = parent.effects
        if isViewWeapon {
            let player = view.predictedPlayerState
            if player.weapon == Weapon.railgun.rawValue, player.weaponState == WeaponState.firing.rawValue {
                let fraction = Float(player.weaponTime) / 1500
                let fade = RenderEntity.colourByte(255 * (1 - fraction))
                gun.shaderColour = SIMD4(fade, 0, fade, 0)
            } else {
                gun.shaderColour = SIMD4(repeating: 255)
            }
        }
        gun.model = weapon.weaponModel
        if gun.model == 0 { return }
        let isFiring = EntityFlags(rawValue: state.entityFlags).contains(.firing)
        if !isViewWeapon {
            entities[slot].player.isLightningFiring = false
            if isFiring, weapon.firingSound != 0 {
                services.addLoopingSound(
                    weapon.firingSound, entity: state.number, origin: entities[slot].lerpOrigin, velocity: .zero,
                    isReal: false)
                entities[slot].player.isLightningFiring = true
            } else if weapon.readySound != 0 {
                services.addLoopingSound(
                    weapon.readySound, entity: state.number, origin: entities[slot].lerpOrigin, velocity: .zero,
                    isReal: false)
            }
        }
        positionEntity(&gun, onTag: "tag_weapon", of: parent, model: parent.model)
        addWeaponWithPowerups(gun, powerups: state.powerups)
        if weapon.barrelModel != 0 {
            var barrel = RenderEntity()
            barrel.lightingOrigin = parent.lightingOrigin
            barrel.shadowPlane = parent.shadowPlane
            barrel.effects = parent.effects
            barrel.model = weapon.barrelModel
            barrel.axis = ClientMath.axis(of: Vector3(0, 0, machineGunSpinAngle(slot: slot)))
            positionRotatedEntity(&barrel, onTag: "tag_barrel", of: gun, model: weapon.weaponModel)
            addWeaponWithPowerups(barrel, powerups: state.powerups)
        }
        let unpredicted = Int(state.clientNumber) & (Self.entityCount - 1)
        try addWeaponFlash(
            gun: gun, parent: parent, weapon: weapon, isViewWeapon: isViewWeapon, slot: slot, unpredicted: unpredicted)
    }

    /// Draws a weapon's muzzle flash with its light, lightning beam and rail trail, while it shows
    /// (the end of `CG_AddPlayerWeapon`).
    ///
    /// The lightning gun, gauntlet and grappling hook flash for as long as they fire; the others for
    /// `MUZZLE_FLASH_TIME` after each shot.
    ///
    /// - Parameters:
    ///   - gun: The weapon as drawn.
    ///   - parent: What holds it.
    ///   - weapon: Its media.
    ///   - isViewWeapon: A Boolean value that indicates whether this is the player's own view weapon.
    ///   - slot: The player's slot in ``entities``, which may be the predicted player's.
    ///   - unpredicted: The slot of the same player as the snapshot has it.
    /// - Throws: `EngineError` when a trace fails.
    private mutating func addWeaponFlash(
        gun: RenderEntity, parent: RenderEntity, weapon: WeaponInformation, isViewWeapon: Bool, slot: Int,
        unpredicted: Int
    ) throws(EngineError) {
        let state = entities[slot].currentState
        let number = state.weapon
        let holdsFire =
            number == Weapon.lightningGun.rawValue || number == Weapon.gauntlet.rawValue
            || number == Weapon.grapplingHook.rawValue
        let isFiring = EntityFlags(rawValue: entities[unpredicted].currentState.entityFlags).contains(.firing)
        if !(holdsFire && isFiring),
            view.time - entities[slot].muzzleFlashTime > Self.muzzleFlashTime, !entities[slot].player.isRailgunFlashing
        {
            return
        }
        var flash = RenderEntity()
        flash.lightingOrigin = parent.lightingOrigin
        flash.shadowPlane = parent.shadowPlane
        flash.effects = parent.effects
        flash.model = weapon.flashModel
        if flash.model == 0 { return }
        flash.axis = ClientMath.axis(of: Vector3(0, 0, random.signedFraction() * 10))
        if number == Weapon.railgun.rawValue {
            let colour = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)].colour1
            flash.shaderColour.x = RenderEntity.colourByte(255 * colour.x)
            flash.shaderColour.y = RenderEntity.colourByte(255 * colour.y)
            flash.shaderColour.z = RenderEntity.colourByte(255 * colour.z)
        }
        positionRotatedEntity(&flash, onTag: "tag_flash", of: gun, model: weapon.weaponModel)
        services.addEntity(flash)
        if isViewWeapon || view.isRenderingThirdPerson || state.number != view.predictedPlayerState.clientNumber {
            try lightningBolt(slot: unpredicted, origin: flash.origin)
            spawnRailTrail(slot: slot, origin: flash.origin)
            let colour = weapon.flashLightColour
            if colour.x != 0 || colour.y != 0 || colour.z != 0 {
                services.addLight(at: flash.origin, intensity: Float(300 + (random.next() & 31)), colour: colour)
            }
        }
    }

    /// Draws a weapon again with each powerup's shell, or with the invisibility shader alone
    /// (`CG_AddWeaponWithPowerups`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - gun: The weapon's part to draw.
    ///   - powerups: The holder's powerups, one bit for each.
    private func addWeaponWithPowerups(_ gun: RenderEntity, powerups: Int32) {
        var gun = gun
        if powerups & (1 << Powerup.invisibility.rawValue) != 0 {
            gun.customShader = level.media.shaders.invisibilityShader
            services.addEntity(gun)
            return
        }
        services.addEntity(gun)
        if powerups & (1 << Powerup.battleSuit.rawValue) != 0 {
            gun.customShader = level.media.shaders.battleWeaponShader
            services.addEntity(gun)
        }
        if powerups & (1 << Powerup.quad.rawValue) != 0 {
            gun.customShader = level.media.shaders.quadWeaponShader
            services.addEntity(gun)
        }
    }

    /// Returns the machine gun barrel's roll, which spins up while firing and coasts down after
    /// (`CG_MachinegunSpinAngle`, `cg_weapons.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Returns: The roll in degrees.
    private mutating func machineGunSpinAngle(slot: Int) -> Float {
        var player = entities[slot].player
        var delta = view.time - player.barrelTime
        let angle: Float
        if player.isBarrelSpinning {
            angle = player.barrelAngle + Float(delta) * Self.spinSpeed
        } else {
            delta = min(delta, Self.coastTime)
            let speed = 0.5 * (Self.spinSpeed + Float(Self.coastTime - delta) / Float(Self.coastTime))
            angle = player.barrelAngle + Float(delta) * speed
        }
        let isFiring = EntityFlags(rawValue: entities[slot].currentState.entityFlags).contains(.firing)
        if player.isBarrelSpinning == !isFiring {
            player.barrelTime = view.time
            player.barrelAngle = ClientMath.angleMod(angle)
            player.isBarrelSpinning = isFiring
        }
        entities[slot].player = player
        return angle
    }

    /// Draws a lightning gun's beam and, where it hits, its crackle (`CG_LightningBolt`, `cg_weapons.c`).
    ///
    /// With `cg_trueLightning` the local player's beam follows the view by that fraction instead of the
    /// angles the server last sent.
    ///
    /// - Parameters:
    ///   - slot: The shooter's slot in ``entities``.
    ///   - origin: The beam's start, the weapon's flash.
    /// - Throws: `EngineError` when the trace fails.
    mutating func lightningBolt(slot: Int, origin: Vector3) throws(EngineError) {
        let entity = entities[slot]
        if entity.currentState.weapon != Weapon.lightningGun.rawValue { return }
        let trueLightning = variable(.trueLightning).value
        var aim = entity.lerpAngles
        if entity.currentState.number == view.predictedPlayerState.clientNumber, trueLightning != 0 {
            for index in 0..<3 {
                var turn = entity.lerpAngles[index] - view.renderViewAngles[index]
                if turn > 180 { turn -= 360 }
                if turn < -180 { turn += 360 }
                var angle = view.renderViewAngles[index] + turn * (1 - trueLightning)
                if angle < 0 { angle += 360 }
                if angle > 360 { angle -= 360 }
                aim[index] = angle
            }
        }
        let forward = GameMath.directions(of: aim).forward
        var muzzle = entity.lerpOrigin
        muzzle.z += Float(GameRules.standingViewHeight)
        muzzle = ClientMath.multiplyAdd(muzzle, 14, forward)
        let end = ClientMath.multiplyAdd(muzzle, NativeGame.lightningRange, forward)
        let trace = try clientTrace(
            from: muzzle, to: end, box: Bounds(minimum: .zero, maximum: .zero), skipping: entity.currentState.number,
            mask: ContentFlags.shot)
        var beam = RenderEntity()
        beam.oldOrigin = trace.endPosition
        beam.origin = origin
        beam.type = RenderEntityKind.lightning.rawValue
        beam.customShader = level.media.shaders.lightningShader
        services.addEntity(beam)
        if trace.fraction < 1 {
            let direction = (beam.oldOrigin - beam.origin).normalized
            var crackle = RenderEntity()
            crackle.model = level.media.models.lightningExplosionModel
            crackle.origin = ClientMath.multiplyAdd(trace.endPosition, -16, direction)
            let pitch = Float(random.next() % 360)
            let yaw = Float(random.next() % 360)
            let roll = Float(random.next() % 360)
            crackle.axis = ClientMath.axis(of: Vector3(pitch, yaw, roll))
            services.addEntity(crackle)
        }
    }

    /// Draws a railgun shot's trail from the flash, when the player's rail is flashing
    /// (`CG_SpawnRailTrail`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - slot: The shooter's slot in ``entities``.
    ///   - origin: The trail's start, the weapon's flash.
    private mutating func spawnRailTrail(slot: Int, origin: Vector3) {
        let entity = entities[slot]
        if entity.currentState.weapon != Weapon.railgun.rawValue || !entity.player.isRailgunFlashing { return }
        let information = level.clients[Int(entity.currentState.clientNumber) & (Self.clientCount - 1)]
        var start = origin
        railTrail(information, start: &start, end: entity.player.railgunImpact)
    }

    /// The barrel's spin while firing, in degrees a millisecond (`SPIN_SPEED`).
    static let spinSpeed: Float = 0.9

    /// How long the barrel coasts to a stop, in milliseconds (`COAST_TIME`).
    static let coastTime: Int32 = 1000

    /// How long a weapon's flash shows after a shot, in milliseconds (`MUZZLE_FLASH_TIME`).
    static let muzzleFlashTime: Int32 = 20
}
