// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the crosshair in the middle of the view, coloured by health when asked and swelling briefly
    /// after a pickup (`CG_DrawCrosshair`, `cg_draw.c`).
    func drawCrosshair() {
        let style = variable(.drawCrosshair).integer
        if style == 0 { return }
        if view.snapshot?.player[.team] == Team.spectator.rawValue { return }
        if view.isRenderingThirdPerson { return }
        // CG_ColorForHealth reads the snapshot's state, not the predicted one.
        if variable(.crosshairHealth).integer != 0, let player = view.snapshot?.player {
            services.setColour(Self.healthColour(health: player[.health], armour: player[.armour]))
        } else {
            services.setColour(nil)
        }
        var blend = Float(view.time - screen.itemPickupBlendTime)
        var width = variable(.crosshairSize).value
        var height = width
        if blend > 0, blend < Float(Self.itemBlobTime) {
            blend /= Float(Self.itemBlobTime)
            width *= 1 + blend
            height *= 1 + blend
        }
        let box = adjusted(
            x: Float(variable(.crosshairX).integer), y: Float(variable(.crosshairY).integer), width: width,
            height: height)
        let crosshairs = level.media.shaders.crosshairs
        let shader = Self.handle(crosshairs, max(style, 0) % Int32(crosshairs.count))
        let renderView = view.renderView
        services.drawStretchPicture(
            x: box.x + Float(renderView.x) + Float(0.5) * (Float(renderView.width) - box.width),
            y: box.y + Float(renderView.y) + Float(0.5) * (Float(renderView.height) - box.height),
            width: box.width, height: box.height, textureCoordinates: [0, 0, 1, 1], shader: shader)
    }

    /// Looks along the view for a visible player and remembers them for the name under the crosshair
    /// (`CG_ScanForCrosshairEntity`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` when no map is loaded.
    private mutating func scanForCrosshairEntity() throws(EngineError) {
        guard let player = view.snapshot?.player else { return }
        let start = view.renderView.origin
        let end = ClientMath.multiplyAdd(start, 131_072, view.renderView.axis.forward)
        let trace = try gameTrace(
            from: start, to: end, box: Bounds(minimum: .zero, maximum: .zero), skipping: player.clientNumber,
            mask: [.solid, .body])
        if trace.entityNumber >= Int32(Self.clientCount) { return }
        let contents = try services.pointContents(trace.result.endPosition, model: 0)
        if contents.contains(.fog) { return }
        if entities[Int(trace.entityNumber)].currentState.powerups & (1 << Int32(Powerup.invisibility.rawValue)) != 0 {
            return
        }
        screen.crosshairClientNumber = trace.entityNumber
        screen.crosshairClientTime = view.time
    }

    /// Draws the name of the player under the crosshair, fading for a second after they leave it
    /// (`CG_DrawCrosshairNames`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` when no map is loaded.
    mutating func drawCrosshairNames() throws(EngineError) {
        if variable(.drawCrosshair).integer == 0 || variable(.drawCrosshairNames).integer == 0 { return }
        if view.isRenderingThirdPerson { return }
        try scanForCrosshairEntity()
        guard let colour = fadeColour(start: screen.crosshairClientTime, total: 1000) else {
            services.setColour(nil)
            return
        }
        let name = level.clients[Int(screen.crosshairClientNumber) & (Self.clientCount - 1)].name
        let width = Float(Self.drawnLength(name) * Self.bigCharacterSize)
        drawBigString(x: Int32(truncating: 320 - width / 2), y: 170, text: name, alpha: colour.w * 0.5)
        services.setColour(nil)
    }

    /// Draws the row of owned weapons while the player is choosing one, with the chosen weapon's name
    /// (`CG_DrawWeaponSelect`, `cg_weapons.c`).
    ///
    /// Showing the row hides the item pickup's icon.
    ///
    /// - Throws: `EngineError` when a weapon's media can't be registered.
    mutating func drawWeaponSelect() throws(EngineError) {
        if view.predictedPlayerState[.health] <= 0 { return }
        guard let colour = fadeColour(start: screen.weaponSelectTime, total: Self.weaponSelectTime),
            let player = view.snapshot?.player
        else { return }
        services.setColour(colour)
        screen.itemPickupTime = 0
        let bits = player[.weapons]
        let owned = (1..<Int32(Self.weaponCount)).filter { bits & (1 << $0) != 0 }
        var x = 320 - Int32(owned.count) * 20
        let y: Int32 = 380
        let shaders = level.media.shaders
        for weapon in owned {
            try registerWeapon(weapon)
            drawPicture(x: Float(x), y: Float(y), width: 32, height: 32, shader: weapons[Int(weapon)].weaponIcon)
            if weapon == view.weaponSelect {
                drawPicture(x: Float(x - 4), y: Float(y - 4), width: 40, height: 40, shader: shaders.selectShader)
            }
            if player.ammunition[Int(weapon)] == 0 {
                drawPicture(x: Float(x), y: Float(y), width: 32, height: 32, shader: shaders.noAmmunitionShader)
            }
            x += 40
        }
        let selected = Int(view.weaponSelect)
        if weapons.indices.contains(selected), let item = weapons[selected].item,
            let name = GameItem.all[item].pickupName
        {
            let width = Self.drawnLength(name) * Self.bigCharacterSize
            drawBigString(x: (640 - width) / 2, y: y - 22, text: name, colour: colour)
        }
        services.setColour(nil)
    }

    /// How long the crosshair swells after a pickup, in milliseconds (`ITEM_BLOB_TIME`).
    static let itemBlobTime: Int32 = 200

    /// How long the weapon row shows after a change, in milliseconds (`WEAPON_SELECT_TIME`).
    static let weaponSelectTime: Int32 = 1400
}
