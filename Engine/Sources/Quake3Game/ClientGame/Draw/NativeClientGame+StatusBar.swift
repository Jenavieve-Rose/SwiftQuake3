// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the status bar along the bottom: ammunition, the player's head, a carried flag, health and
    /// armour (`CG_DrawStatusBar`, `cg_draw.c`).
    ///
    /// The health number's colour is left set when the player has no armour, as in id, so the next
    /// drawing starts in that colour until it sets its own.
    mutating func drawStatusBar() {
        if variable(.drawStatus).integer == 0 { return }
        guard let player = view.snapshot?.player else { return }
        drawTeamBackground(x: 0, y: 420, width: 640, height: 60, alpha: 0.33, team: player[.team])
        let weapon = entities[Int(player.clientNumber)].currentState.weapon
        let iconX = Float(Self.characterWidth * 3 + Self.textIconSpace)
        let iconSize = Float(Self.iconSize)
        if weapon != 0, weapons.indices.contains(Int(weapon)), weapons[Int(weapon)].ammunitionModel != 0 {
            let angles = Vector3(0, 90 + 20 * GameMath.sine(Float(view.time) / 1000), 0)
            draw3DModel(
                x: iconX, y: 432, width: iconSize, height: iconSize, model: weapons[Int(weapon)].ammunitionModel,
                skin: 0, origin: Vector3(70, 0, 0), angles: angles)
        }
        drawStatusBarHead(x: 185 + iconX)
        let flagX = 185 + iconX + iconSize
        let predicted = view.predictedPlayerState
        if predicted.powerups[Powerup.redFlag.rawValue] != 0 {
            drawFlagModel(
                x: flagX, y: 480 - iconSize, width: iconSize, height: iconSize, team: Team.red.rawValue,
                isForced2D: false)
        } else if predicted.powerups[Powerup.blueFlag.rawValue] != 0 {
            drawFlagModel(
                x: flagX, y: 480 - iconSize, width: iconSize, height: iconSize, team: Team.blue.rawValue,
                isForced2D: false)
        } else if predicted.powerups[Powerup.neutralFlag.rawValue] != 0 {
            drawFlagModel(
                x: flagX, y: 480 - iconSize, width: iconSize, height: iconSize, team: Team.free.rawValue,
                isForced2D: false)
        }
        if player[.armour] != 0 {
            let angles = Vector3(0, Float((view.time & 2047) * 360) / 2048, 0)
            draw3DModel(
                x: 370 + iconX, y: 432, width: iconSize, height: iconSize, model: level.media.models.armourModel,
                skin: 0, origin: Vector3(90, 0, -10), angles: angles)
        }
        if weapon != 0 { drawAmmunition(player.ammunition[Int(weapon) & 15], iconX: iconX) }
        let health = player[.health]
        if health > 100 {
            services.setColour(Self.statusColours[3])
        } else if health > 25 {
            services.setColour(Self.statusColours[0])
        } else if health > 0 {
            services.setColour(Self.statusColours[Int((view.time >> 8) & 1)])
        } else {
            services.setColour(Self.statusColours[1])
        }
        drawField(x: 185, y: 432, width: 3, value: health)
        // CG_ColorForHealth reads the snapshot's state, not the predicted one.
        services.setColour(Self.healthColour(health: player[.health], armour: player[.armour]))
        let armour = player[.armour]
        if armour > 0 {
            services.setColour(Self.statusColours[0])
            drawField(x: 370, y: 432, width: 3, value: armour)
            services.setColour(nil)
            if variable(.draw3DIcons).integer == 0, variable(.drawIcons).integer != 0 {
                drawPicture(
                    x: 370 + iconX, y: 432, width: iconSize, height: iconSize,
                    shader: level.media.shaders.armourIcon)
            }
        }
    }

    /// Draws the ammunition count, grey while the weapon is busy firing, and its icon when 3D icons are off
    /// (part of `CG_DrawStatusBar`).
    ///
    /// - Parameters:
    ///   - value: The ammunition; −1, an unlimited weapon, draws nothing.
    ///   - iconX: The left of the icon in the layout.
    private func drawAmmunition(_ value: Int32, iconX: Float) {
        if value <= -1 { return }
        let predicted = view.predictedPlayerState
        let isBusy = predicted.weaponState == WeaponState.firing.rawValue && predicted.weaponTime > 100
        services.setColour(Self.statusColours[isBusy ? 2 : 0])
        drawField(x: 0, y: 432, width: 3, value: value)
        services.setColour(nil)
        if variable(.draw3DIcons).integer == 0, variable(.drawIcons).integer != 0 {
            let slot = Int(predicted.weapon)
            if weapons.indices.contains(slot), weapons[slot].ammunitionIcon != 0 {
                let icon = weapons[slot].ammunitionIcon
                drawPicture(x: iconX, y: 432, width: Float(Self.iconSize), height: Float(Self.iconSize), shader: icon)
            }
        }
    }

    /// Draws the player's head in the status bar, flinching toward a hurt and otherwise glancing about at
    /// random (`CG_DrawStatusBarHead`, `cg_draw.c`).
    ///
    /// - Parameter x: The left of the head in the layout, before a flinch moves it.
    private mutating func drawStatusBarHead(x: Float) {
        var x = x
        let size: Float
        let elapsed = Float(view.time) - screen.damageTime
        if screen.damageTime != 0, elapsed < Float(Self.damageTime) {
            let fraction = elapsed / Float(Self.damageTime)
            size = 60 * (Float(1.5) - fraction * Float(0.5))
            let stretch = size - 60
            x -= stretch * Float(0.5) + screen.damageX * stretch * Float(0.5)
            screen.headStartYaw = 180 + screen.damageX * 45
            screen.headEndYaw = 180 + 20 * GameMath.cosine(random.signedFraction() * GameMath.pi)
            screen.headEndPitch = 5 * GameMath.cosine(random.signedFraction() * GameMath.pi)
            screen.headStartTime = view.time
            screen.headEndTime = Int32(truncating: Float(view.time + 100) + random.fraction() * 2000)
        } else {
            if view.time >= screen.headEndTime {
                screen.headStartYaw = screen.headEndYaw
                screen.headStartPitch = screen.headEndPitch
                screen.headStartTime = screen.headEndTime
                screen.headEndTime = Int32(truncating: Float(view.time + 100) + random.fraction() * 2000)
                screen.headEndYaw = 180 + 20 * GameMath.cosine(random.signedFraction() * GameMath.pi)
                screen.headEndPitch = 5 * GameMath.cosine(random.signedFraction() * GameMath.pi)
            }
            size = 60
        }
        if screen.headStartTime > view.time { screen.headStartTime = view.time }
        var fraction = Float(view.time - screen.headStartTime) / Float(screen.headEndTime - screen.headStartTime)
        fraction = fraction * fraction * (3 - 2 * fraction)
        let angles = Vector3(
            screen.headStartPitch + (screen.headEndPitch - screen.headStartPitch) * fraction,
            screen.headStartYaw + (screen.headEndYaw - screen.headStartYaw) * fraction, 0)
        drawHead(
            x: x, y: 480 - size, width: size, height: size, client: view.snapshot?.player.clientNumber ?? 0,
            angles: angles)
    }

    /// The status bar's colours: normal, low or hurt, busy, and over 100 health (`colors` in `CG_DrawStatusBar`).
    static let statusColours: [SIMD4<Float>] = [
        [1, 0.69, 0, 1], [1, 0.2, 0.2, 1], [0.5, 0.5, 0.5, 1], [1, 1, 1, 1],
    ]
}
