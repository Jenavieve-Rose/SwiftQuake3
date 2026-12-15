// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws a number in the status bar's big digits, right-aligned in `width` digits (`CG_DrawField`, `cg_draw.c`).
    ///
    /// The value is clamped to what fits: 0–9 in one digit, −9–99 in two, −99–999 in three, −999–9999 in
    /// four; five digits are the most drawn.
    ///
    /// - Parameters:
    ///   - x: The left of the field in the layout.
    ///   - y: The top in the layout.
    ///   - width: The field's width in digits; below 1 draws nothing.
    ///   - value: The number.
    func drawField(x: Int32, y: Int32, width: Int32, value: Int32) {
        if width < 1 { return }
        let width = min(width, 5)
        var value = value
        switch width {
        case 1: value = max(min(value, 9), 0)
        case 2: value = max(min(value, 99), -9)
        case 3: value = max(min(value, 999), -99)
        case 4: value = max(min(value, 9999), -999)
        default: break
        }
        let digits = Array(String(value).utf8)
        let length = min(Int32(digits.count), width)
        var left = x + 2 + Self.characterWidth * (width - length)
        let shaders = level.media.shaders.numbers
        for digit in digits.prefix(Int(length)) {
            let frame = digit == UInt8(ascii: "-") ? Self.minusFrame : Int32(digit &- UInt8(ascii: "0"))
            drawPicture(
                x: Float(left), y: Float(y), width: Float(Self.characterWidth), height: Float(Self.characterHeight),
                shader: Self.handle(shaders, frame))
            left += Self.characterWidth
        }
    }

    /// Draws a model in a box of the screen, as its own small scene with no world
    /// (`CG_Draw3DModel`, `cg_draw.c`).
    ///
    /// Nothing is drawn unless both `cg_draw3dIcons` and `cg_drawIcons` are on. It clears the scene, so it
    /// is called only after the 3D view is drawn.
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - model: The model.
    ///   - skin: The model's skin, or 0 for its own.
    ///   - origin: Where the model sits in front of the camera, which looks along +x.
    ///   - angles: The model's pitch, yaw and roll in degrees.
    func draw3DModel(
        x: Float, y: Float, width: Float, height: Float, model: Int32, skin: Int32, origin: Vector3, angles: Vector3
    ) {
        if variable(.draw3DIcons).integer == 0 || variable(.drawIcons).integer == 0 { return }
        let box = adjusted(x: x, y: y, width: width, height: height)
        var entity = RenderEntity()
        entity.axis = ClientMath.axis(of: angles)
        entity.origin = origin
        entity.model = model
        entity.customSkin = skin
        entity.effects = RenderFlags.noShadow
        var scene = RenderView()
        scene.flags = RenderViewFlags.noWorldModel
        scene.axis = .identity
        scene.horizontalFieldOfView = 30
        scene.verticalFieldOfView = 30
        scene.x = Int32(truncating: box.x)
        scene.y = Int32(truncating: box.y)
        scene.width = Int32(truncating: box.width)
        scene.height = Int32(truncating: box.height)
        scene.time = view.time
        services.clearScene()
        services.addEntity(entity)
        services.renderScene(scene)
    }

    /// Draws a player's head, as a turning model or as its icon, and marks a deferred player
    /// (`CG_DrawHead`, `cg_draw.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - client: The player's client number.
    ///   - angles: The head's pitch, yaw and roll in degrees.
    func drawHead(x: Float, y: Float, width: Float, height: Float, client: Int32, angles: Vector3) {
        guard level.clients.indices.contains(Int(client)) else { return }
        let information = level.clients[Int(client)]
        if variable(.draw3DIcons).integer != 0 {
            if information.headModel == 0 { return }
            let bounds = services.modelBounds(information.headModel)
            var origin = Vector3(
                0, Float(0.5) * (bounds.minimum.y + bounds.maximum.y),
                Float(-0.5) * (bounds.minimum.z + bounds.maximum.z))
            let length = Float(0.7) * (bounds.maximum.z - bounds.minimum.z)
            origin.x = length / Float(0.268)
            origin += information.headOffset
            draw3DModel(
                x: x, y: y, width: width, height: height, model: information.headModel, skin: information.headSkin,
                origin: origin, angles: angles)
        } else if variable(.drawIcons).integer != 0 {
            drawPicture(x: x, y: y, width: width, height: height, shader: information.modelIcon)
        }
        if information.isDeferred {
            drawPicture(x: x, y: y, width: width, height: height, shader: level.media.shaders.deferShader)
        }
    }

    /// Draws a team's flag, as a turning model or as its item's icon (`CG_DrawFlagModel`, `cg_draw.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - team: The flag's team: red, blue, or free for the neutral flag; any other draws nothing.
    ///   - isForced2D: A Boolean value that indicates whether to draw the icon even with 3D icons on.
    func drawFlagModel(x: Float, y: Float, width: Float, height: Float, team: Int32, isForced2D: Bool) {
        let models = level.media.models
        if !isForced2D, variable(.draw3DIcons).integer != 0 {
            let bounds = services.modelBounds(models.redFlagModel)
            var origin = Vector3(
                0, Float(0.5) * (bounds.minimum.y + bounds.maximum.y),
                Float(-0.5) * (bounds.minimum.z + bounds.maximum.z))
            let length = Float(0.5) * (bounds.maximum.z - bounds.minimum.z)
            origin.x = length / Float(0.268)
            let angles = Vector3(0, 60 * GameMath.sine(Float(view.time) / 2000), 0)
            let model: Int32
            switch team {
            case Team.red.rawValue: model = models.redFlagModel
            case Team.blue.rawValue: model = models.blueFlagModel
            case Team.free.rawValue: model = models.neutralFlagModel
            default: return
            }
            draw3DModel(
                x: x, y: y, width: width, height: height, model: model, skin: 0, origin: origin, angles: angles)
        } else if variable(.drawIcons).integer != 0 {
            let powerup: Powerup
            switch team {
            case Team.red.rawValue: powerup = .redFlag
            case Team.blue.rawValue: powerup = .blueFlag
            case Team.free.rawValue: powerup = .neutralFlag
            default: return
            }
            if let item = Self.powerupItem(Int32(powerup.rawValue)) {
                drawPicture(x: x, y: y, width: width, height: height, shader: items[item].icon)
            }
        }
    }

    /// Returns the index of the item that gives a powerup (`BG_FindItemForPowerup`, `bg_misc.c`).
    ///
    /// - Parameter powerup: The powerup's number, a ``Powerup`` raw value; others find nothing.
    /// - Returns: The item's index in `GameItem.all`, or `nil` when no item gives it.
    static func powerupItem(_ powerup: Int32) -> Int? {
        GameItem.all.indices.first {
            let item = GameItem.all[$0]
            return [.powerup, .team, .persistentPowerup].contains(item.kind) && item.tag == powerup
        }
    }

    /// Fills a box with a team's colour behind the status bar or a score (`CG_DrawTeamBackground`, `cg_draw.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - alpha: The alpha, from 0 to 1.
    ///   - team: The team; only red and blue draw anything.
    func drawTeamBackground(x: Int32, y: Int32, width: Int32, height: Int32, alpha: Float, team: Int32) {
        let colour: SIMD4<Float>
        switch team {
        case Team.red.rawValue: colour = [1, 0, 0, alpha]
        case Team.blue.rawValue: colour = [0, 0, 1, alpha]
        default: return
        }
        services.setColour(colour)
        drawPicture(
            x: Float(x), y: Float(y), width: Float(width), height: Float(height),
            shader: level.media.shaders.teamStatusBar)
        services.setColour(nil)
    }

    /// The width of a status-bar digit in the layout (`CHAR_WIDTH`).
    static let characterWidth: Int32 = 32

    /// The height of a status-bar digit in the layout (`CHAR_HEIGHT`).
    static let characterHeight: Int32 = 48

    /// The gap between a status-bar number and its icon (`TEXT_ICON_SPACE`).
    static let textIconSpace: Int32 = 4

    /// The size of a status-bar icon in the layout (`ICON_SIZE`).
    static let iconSize: Int32 = 48

    /// The digit picture of the minus sign (`STAT_MINUS`).
    static let minusFrame: Int32 = 10
}
