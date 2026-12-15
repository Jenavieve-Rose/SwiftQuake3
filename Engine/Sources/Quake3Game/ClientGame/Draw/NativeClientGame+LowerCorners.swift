// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the lower-right column, bottom up: the team overlay, the scores and the running powerups
    /// (`CG_DrawLowerRight`, `cg_draw.c`).
    mutating func drawLowerRight() {
        var y = Float(480 - Self.iconSize)
        if level.gameType >= GameType.team.rawValue, variable(.drawTeamOverlay).integer == 2 {
            y = drawTeamOverlay(y: y, isRight: true, isUpper: false)
        }
        y = drawScores(y: y)
        _ = drawPowerups(y: y)
    }

    /// Draws the lower-left column, bottom up: the team overlay and the last item picked up
    /// (`CG_DrawLowerLeft`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` when the item's media can't be registered.
    mutating func drawLowerLeft() throws(EngineError) {
        var y = Float(480 - Self.iconSize)
        if level.gameType >= GameType.team.rawValue, variable(.drawTeamOverlay).integer == 3 {
            y = drawTeamOverlay(y: y, isRight: false, isUpper: false)
        }
        _ = try drawPickupItem(y: Int32(truncating: y))
    }

    /// Draws the two scores that matter: the teams' in a team game with the flags' states in capture the
    /// flag, otherwise the leader's and the player's, and then the limit (`CG_DrawScores`, `cg_draw.c`).
    ///
    /// - Parameter y: The bottom of the free space in the layout.
    /// - Returns: The bottom of the space left above.
    private func drawScores(y: Float) -> Float {
        let y = y - Float(Self.bigCharacterSize + 8)
        var top = y
        var x: Int32 = 640
        let team = view.snapshot?.player[.team] ?? 0
        let shaders = level.media.shaders
        func box(_ value: Int32, colour: SIMD4<Float>, isSelected: Bool) -> Int32 {
            let text = QVMFormat.format("%2i", arguments: [.integer(value)])
            let width = Self.drawnLength(text) * Self.bigCharacterSize + 8
            x -= width
            fillRectangle(
                x: Float(x), y: y - 4, width: Float(width), height: Float(Self.bigCharacterSize + 8), colour: colour)
            if isSelected {
                drawPicture(
                    x: Float(x), y: y - 4, width: Float(width), height: Float(Self.bigCharacterSize + 8),
                    shader: shaders.selectShader)
            }
            drawBigString(x: x + 4, y: Int32(truncating: y), text: text, alpha: 1)
            return width
        }
        func flag(_ status: Int32, shaders flags: [Int32], width: Int32) {
            guard level.gameType == GameType.captureTheFlag.rawValue, status >= 0, status <= 2 else { return }
            top = y - Float(Self.bigCharacterSize) - 8
            drawPicture(
                x: Float(x), y: top - 4, width: Float(width), height: Float(Self.bigCharacterSize + 8),
                shader: flags[Int(status)])
        }
        func limit(_ value: Int32) {
            if value == 0 { return }
            let text = QVMFormat.format("%2i", arguments: [.integer(value)])
            x -= Self.drawnLength(text) * Self.bigCharacterSize + 8
            drawBigString(x: x + 4, y: Int32(truncating: y), text: text, alpha: 1)
        }
        let first = level.firstScore
        if level.gameType >= GameType.team.rawValue {
            var width = box(level.secondScore, colour: [0, 0, 1, 0.33], isSelected: team == Team.blue.rawValue)
            flag(level.blueFlag, shaders: shaders.blueFlags, width: width)
            width = box(first, colour: [1, 0, 0, 0.33], isSelected: team == Team.red.rawValue)
            flag(level.redFlag, shaders: shaders.redFlags, width: width)
            limit(level.gameType >= GameType.captureTheFlag.rawValue ? level.captureLimit : level.fragLimit)
        } else {
            let score = view.snapshot?.player[.score] ?? 0
            let isSpectator = team == Team.spectator.rawValue
            let second = first != score ? score : level.secondScore
            let grey: SIMD4<Float> = [0.5, 0.5, 0.5, 0.33]
            if second != Self.scoreNotPresent {
                let isMine = !isSpectator && score == second && score != first
                _ = box(second, colour: isMine ? [1, 0, 0, 0.33] : grey, isSelected: isMine)
            }
            if first != Self.scoreNotPresent {
                let isMine = !isSpectator && score == first
                _ = box(first, colour: isMine ? [0, 0, 1, 0.33] : grey, isSelected: isMine)
            }
            limit(level.fragLimit)
        }
        return top - 8
    }

    /// Draws each running powerup's icon and seconds left, soonest to run out at the bottom, blinking in
    /// its last five seconds and swelling just after pickup (`CG_DrawPowerups`, `cg_draw.c`).
    ///
    /// - Parameter y: The bottom of the free space in the layout.
    /// - Returns: The top of the column drawn.
    private func drawPowerups(y: Float) -> Float {
        guard let player = view.snapshot?.player, player[.health] > 0 else { return y }
        var running: [(powerup: Int32, left: Int32)] = []
        for index in 0..<Self.powerupCount where player.powerups[index] != 0 {
            let left = player.powerups[index] - view.time
            if left < 0 || left > 999_000 { continue }
            let slot = running.firstIndex { $0.left >= left } ?? running.count
            running.insert((Int32(index), left), at: slot)
        }
        var y = y
        let x = 640 - Self.iconSize - Self.characterWidth * 2
        let size = Float(Self.iconSize)
        for (powerup, left) in running {
            guard let item = Self.powerupItem(powerup) else { continue }
            y -= size
            services.setColour([1, 0.2, 0.2, 1])
            drawField(x: x, y: Int32(truncating: y), width: 2, value: left / 1000)
            let end = player.powerups[Int(powerup)]
            if end - view.time >= Self.powerupBlinks * Self.powerupBlinkTime {
                services.setColour(nil)
            } else {
                var fraction = Float(end - view.time) / Float(Self.powerupBlinkTime)
                fraction -= Float(Int32(truncating: fraction))
                services.setColour(SIMD4(repeating: fraction))
            }
            var drawn = size
            if screen.powerupActive == powerup, view.time - screen.powerupTime < Self.pulseTime {
                let fraction = 1 - (Float(view.time) - Float(screen.powerupTime)) / Float(Self.pulseTime)
                drawn = size * (1 + Float(0.5) * fraction)
            }
            drawPicture(
                x: 640 - drawn, y: y + Float(Self.iconSize / 2) - drawn / 2, width: drawn, height: drawn,
                shader: services.registerShader(GameItem.all[item].icon ?? "", hasMipmaps: true))
        }
        services.setColour(nil)
        return y
    }

    /// Draws the last item picked up, fading over three seconds (`CG_DrawPickupItem`, `cg_draw.c`).
    ///
    /// - Parameter y: The bottom of the free space in the layout.
    /// - Returns: The top of the icon's row.
    /// - Throws: `EngineError` when the item's media can't be registered.
    private mutating func drawPickupItem(y: Int32) throws(EngineError) -> Int32 {
        guard let player = view.snapshot?.player, player[.health] > 0 else { return y }
        let y = y - Self.iconSize
        let item = Int(screen.itemPickup)
        if item != 0, let colour = fadeColour(start: screen.itemPickupTime, total: 3000) {
            try registerItemVisuals(item)
            services.setColour(colour)
            drawPicture(
                x: 8, y: Float(y), width: Float(Self.iconSize), height: Float(Self.iconSize), shader: items[item].icon)
            // id passes the colour's red, which is always 1, as the alpha.
            drawBigString(
                x: Self.iconSize + 16, y: y + (Self.iconSize / 2 - Self.bigCharacterSize / 2),
                text: GameItem.all[item].pickupName ?? "", alpha: colour.x)
            services.setColour(nil)
        }
        return y
    }

    /// Draws the held item's icon at the right edge (`CG_DrawHoldableItem`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` when the item's media can't be registered.
    mutating func drawHoldableItem() throws(EngineError) {
        let item = Int(view.snapshot?.player[.holdableItem] ?? 0)
        if item == 0 { return }
        try registerItemVisuals(item)
        drawPicture(
            x: Float(640 - Self.iconSize), y: Float((480 - Self.iconSize) / 2), width: Float(Self.iconSize),
            height: Float(Self.iconSize), shader: items[item].icon)
    }

    /// The score that marks an empty place on the scoreboard (`SCORE_NOT_PRESENT`).
    static let scoreNotPresent: Int32 = -9999

    /// How long a powerup's icon swells after pickup, in milliseconds (`PULSE_TIME`).
    static let pulseTime: Int32 = 200
}
