// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Draws the tiled background around a view smaller than the window (`CG_TileClear`, `cg_drawtools.c`).
    func clearTiles() {
        let width = level.screenSize.width
        let height = level.screenSize.height
        let view = view.renderView
        if view.x == 0, view.y == 0, view.width == width, view.height == height { return }
        let top = view.y
        let bottom = top + view.height - 1
        let left = view.x
        let right = left + view.width - 1
        let shader = level.media.shaders.backTileShader
        clearTileBox(x: 0, y: 0, width: width, height: top, shader: shader)
        clearTileBox(x: 0, y: bottom, width: width, height: height - bottom, shader: shader)
        clearTileBox(x: 0, y: top, width: left, height: bottom - top + 1, shader: shader)
        clearTileBox(x: right, y: top, width: width - right, height: bottom - top + 1, shader: shader)
    }

    /// Draws a tiled shader over a rectangle of the window, in 64-pixel tiles (`CG_TileClearBox`).
    ///
    /// - Parameters:
    ///   - x: The left in pixels.
    ///   - y: The top in pixels.
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    ///   - shader: The shader.
    private func clearTileBox(x: Int32, y: Int32, width: Int32, height: Int32, shader: Int32) {
        let coordinates = SIMD4<Float>(
            Float(Double(x) / 64.0), Float(Double(y) / 64.0), Float(Double(x + width) / 64.0),
            Float(Double(y + height) / 64.0))
        services.drawStretchPicture(
            x: Float(x), y: Float(y), width: Float(width), height: Float(height), textureCoordinates: coordinates,
            shader: shader)
    }

    /// Returns white fading out over the last 200 milliseconds of a time, or `nil` before it or after it
    /// (`CG_FadeColor`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - start: The level time it started, or 0 for never.
    ///   - total: How long it lasts in milliseconds.
    /// - Returns: The colour, or `nil` when nothing is drawn.
    func fadeColour(start: Int32, total: Int32) -> SIMD4<Float>? {
        if start == 0 { return nil }
        let elapsed = view.time - start
        if elapsed >= total { return nil }
        // `(totalMsec - t) * 1.0/FADE_TIME` multiplies by 1 and then divides: 160 / 200 is 0.8 exactly, where
        // 160 times 0.005 is not.
        let alpha: Float = total - elapsed < Self.fadeTime ? Float(total - elapsed) / Float(Self.fadeTime) : 1
        return [1, 1, 1, alpha]
    }

    /// Returns a team's colour: red, blue, grey for spectators, white otherwise (`CG_TeamColor`).
    ///
    /// - Parameter team: The team, as a `team_t` number.
    /// - Returns: The colour.
    static func teamColour(_ team: Int32) -> SIMD4<Float> {
        switch team {
        case Int32(Team.red.rawValue): [1, 0.2, 0.2, 1]
        case Int32(Team.blue.rawValue): [0.2, 0.2, 1, 1]
        case Int32(Team.spectator.rawValue): [0.7, 0.7, 0.7, 1]
        default: [1, 1, 1, 1]
        }
    }

    /// Returns the colour for health and armour: white when strong, through yellow, to red, and black when dead
    /// (`CG_GetColorForHealth`, `cg_drawtools.c`).
    ///
    /// Armour counts up to what it would protect, at two thirds of damage.
    ///
    /// - Parameters:
    ///   - health: The health.
    ///   - armour: The armour.
    /// - Returns: The colour.
    static func healthColour(health: Int32, armour: Int32) -> SIMD4<Float> {
        if health <= 0 { return [0, 0, 0, 1] }
        // The bytecode's compiler folds `1.0 - ARMOR_PROTECTION` in double precision.
        let maximum = Int32(truncating: Float(health) * Float(0.66) / Float(1.0 - 0.66))
        let total = health + min(armour, maximum)
        var colour = SIMD4<Float>(1, 0, 0, 1)
        if total >= 100 {
            colour.z = 1
        } else if total >= 66 {
            colour.z = Float(total - 66) / 33.0
        }
        if total > 60 {
            colour.y = 1
        } else if total >= 30 {
            colour.y = Float(total - 30) / 30.0
        }
        return colour
    }

    /// The milliseconds over which fading text fades out (`FADE_TIME`, `cg_local.h`).
    static let fadeTime: Int32 = 200
}
