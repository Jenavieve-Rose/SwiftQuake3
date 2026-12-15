// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Draws the loading screen: the map's picture, the icons loaded so far, what is loading and the server's
    /// rules (`CG_DrawInformation`, `cg_info.c`).
    func drawInformation() {
        let information = configurationString(0)
        let system = configurationString(1)
        var picture = shader("levelshots/\(Self.value(of: "mapname", in: information)).tga", hasMipmaps: false)
        if picture == 0 {
            picture = shader("menu/art/unknownmap", hasMipmaps: false)
        }
        services.setColour(nil)
        drawPicture(x: 0, y: 0, width: 640, height: 480, shader: picture)
        let detail = shader("levelShotDetail")
        services.drawStretchPicture(
            x: 0, y: 0, width: Float(level.screenSize.width), height: Float(level.screenSize.height),
            textureCoordinates: [0, 0, 2.5, 2], shader: detail)
        drawLoadingIcons()

        let style: TextStyle = [.centre, .smallFont, .dropShadow]
        let white = SIMD4<Float>(1, 1, 1, 1)
        let status = view.infoScreenText.isEmpty ? "Awaiting snapshot..." : "Loading... \(view.infoScreenText)"
        drawProportionalString(x: 320, y: 96, text: status, style: style, colour: white)

        var y: Int32 = 148
        func line(_ text: String) {
            drawProportionalString(x: 320, y: y, text: text, style: style, colour: white)
            y += Self.proportionalHeight
        }
        if services.variableText("sv_running").bytecodeInteger == 0 {
            line(Self.limited(Self.value(of: "sv_hostname", in: information), to: 1024).withoutColourCodes)
            if Self.value(of: "sv_pure", in: system).hasPrefix("1") {
                line("Pure Server")
            }
            let message = configurationString(GameConfigurationStrings.messageOfTheDay)
            if !message.isEmpty {
                line(message)
            }
            y += 10
        }
        let message = configurationString(GameConfigurationStrings.message)
        if !message.isEmpty {
            line(message)
        }
        if Self.value(of: "sv_cheats", in: system).hasPrefix("1") {
            line("CHEATS ARE ENABLED")
        }
        line(Self.gameTypeName(level.gameType))
        let timeLimit = Self.value(of: "timelimit", in: information).bytecodeInteger
        if timeLimit != 0 {
            line("timelimit \(timeLimit)")
        }
        if level.gameType < GameType.captureTheFlag.rawValue {
            let fragLimit = Self.value(of: "fraglimit", in: information).bytecodeInteger
            if fragLimit != 0 {
                line("fraglimit \(fragLimit)")
            }
        }
        if level.gameType >= GameType.captureTheFlag.rawValue {
            let captureLimit = Self.value(of: "capturelimit", in: information).bytecodeInteger
            if captureLimit != 0 {
                line("capturelimit \(captureLimit)")
            }
        }
    }

    /// Draws the loaded players' icons in a row, and the items' in two rows of 13 (`CG_DrawLoadingIcons`).
    private func drawLoadingIcons() {
        for (index, icon) in loading.playerIcons.enumerated() {
            drawPicture(x: Float(16 + index * 78), y: 284, width: 64, height: 64, shader: icon)
        }
        for (index, icon) in loading.itemIcons.enumerated() {
            let y: Float = index >= 13 ? 400 : 360
            drawPicture(x: Float(16 + index % 13 * 48), y: y, width: 32, height: 32, shader: icon)
        }
    }

    /// Returns the loading screen's name of a game type (`CG_DrawInformation`, `cg_info.c`).
    ///
    /// - Parameter type: The game type, as a `gametype_t` number.
    /// - Returns: The name, or `Unknown Gametype` for *Team Arena*'s types.
    static func gameTypeName(_ type: Int32) -> String {
        switch GameType(rawValue: type) {
        case .freeForAll: "Free For All"
        case .singlePlayer: "Single Player"
        case .tournament: "Tournament"
        case .team: "Team Deathmatch"
        case .captureTheFlag: "Capture The Flag"
        default: "Unknown Gametype"
        }
    }
}
