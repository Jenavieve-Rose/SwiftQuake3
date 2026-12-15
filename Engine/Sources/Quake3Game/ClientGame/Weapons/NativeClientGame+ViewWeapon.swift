// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the player's own weapon in front of the view, bobbing with their steps
    /// (`CG_AddViewWeapon`, `cg_weapons.c`).
    ///
    /// Nothing is drawn for spectators, at intermission or in the third person. With `cg_drawGun` off only
    /// the lightning beam is drawn, from just below the eye.
    ///
    /// ```swift
    /// try addViewWeapon()
    /// ```
    ///
    /// - Throws: `EngineError` when the weapon's media or a trace fail.
    mutating func addViewWeapon() throws(EngineError) {
        let player = view.predictedPlayerState
        if player[.team] == Team.spectator.rawValue { return }
        if player.movementType == MovementType.intermission.rawValue { return }
        if view.isRenderingThirdPerson { return }
        let viewAxis = view.renderView.axis
        if variable(.drawGun).integer == 0 {
            if EntityFlags(rawValue: player.entityFlags).contains(.firing) {
                let origin = ClientMath.multiplyAdd(view.renderView.origin, -8, viewAxis.up)
                try lightningBolt(slot: Int(player.clientNumber) & (Self.entityCount - 1), origin: origin)
            }
            return
        }
        if view.isTestGun { return }
        let fieldOfView = variable(.fieldOfView).integer
        let fieldOfViewOffset: Float = fieldOfView > 90 ? -0.2 * Float(fieldOfView - 90) : 0
        try registerWeapon(player.weapon)
        let weapon = weapons[Int(player.weapon) & (Self.weaponCount - 1)]
        var hand = RenderEntity()
        let position = weaponPosition()
        hand.origin = ClientMath.multiplyAdd(position.origin, variable(.gunX).value, viewAxis.forward)
        hand.origin = ClientMath.multiplyAdd(hand.origin, variable(.gunY).value, viewAxis.left)
        hand.origin = ClientMath.multiplyAdd(hand.origin, variable(.gunZ).value + fieldOfViewOffset, viewAxis.up)
        hand.axis = ClientMath.axis(of: position.angles)
        // cg_gun_frame is never registered in 1.32b, so id always takes the torso's frames.
        let entity = entities[Self.predictedSlot]
        let information = level.clients[Int(entity.currentState.clientNumber) & (Self.clientCount - 1)]
        hand.frame = Self.weaponFrame(forTorsoFrame: entity.player.torso.frame, of: information)
        hand.oldFrame = Self.weaponFrame(forTorsoFrame: entity.player.torso.oldFrame, of: information)
        hand.backLerp = entity.player.torso.backLerp
        hand.model = weapon.handsModel
        hand.effects = RenderFlags.depthHack | RenderFlags.firstPerson | RenderFlags.minimumLight
        try addPlayerWeapon(parent: hand, isViewWeapon: true, slot: Self.predictedSlot, team: player[.team])
    }

    /// Returns the frame of the hands' model that matches a frame of the torso's
    /// (`CG_MapTorsoToWeaponFrame`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - frame: The torso's frame.
    ///   - information: The player, whose animations give the torso's ranges.
    /// - Returns: The hands' frame: 6 to 14 while dropping, 1 to 6 while attacking, or 0.
    private static func weaponFrame(forTorsoFrame frame: Int32, of information: ClientInformation) -> Int32 {
        let drop = information.animations[Int(Animation.torsoDrop.rawValue)].firstFrame
        if frame >= drop, frame < drop + 9 { return frame - drop + 6 }
        for animation in [Animation.torsoAttack, .torsoAttack2] {
            let first = information.animations[Int(animation.rawValue)].firstFrame
            if frame >= first, frame < first + 6 { return 1 + frame - first }
        }
        return 0
    }

    /// Returns the view weapon's origin and angles: the eye, swayed by the step bob, the landing dip and an
    /// idle drift (`CG_CalculateWeaponPosition`, `cg_weapons.c`).
    ///
    /// - Returns: The origin and the angles as pitch, yaw and roll.
    private func weaponPosition() -> (origin: Vector3, angles: Vector3) {
        var origin = view.renderView.origin
        var angles = view.renderViewAngles
        let speed = view.horizontalSpeed
        let scale = view.bobCycle & 1 != 0 ? -speed : speed
        angles.z += scale * view.bobFractionSine * 0.005
        angles.y += scale * view.bobFractionSine * 0.01
        angles.x += speed * view.bobFractionSine * 0.005
        let delta = view.time - view.landTime
        if delta < Self.landDeflectTime {
            origin.z += view.landChange * 0.25 * Float(delta) / Float(Self.landDeflectTime)
        } else if delta < Self.landDeflectTime + Self.landReturnTime {
            origin.z +=
                view.landChange * 0.25 * Float(Self.landDeflectTime + Self.landReturnTime - delta)
                / Float(Self.landReturnTime)
        }
        let drift = speed + 40
        let sine = GameMath.sine(Float(view.time) * 0.001)
        angles.z += drift * sine * 0.01
        angles.y += drift * sine * 0.01
        angles.x += drift * sine * 0.01
        return (origin, angles)
    }

    /// How long the view dips after a landing, in milliseconds (`LAND_DEFLECT_TIME`, `cg_local.h`).
    static let landDeflectTime: Int32 = 150

    /// How long the view takes to come back up after the dip, in milliseconds (`LAND_RETURN_TIME`).
    static let landReturnTime: Int32 = 300
}
