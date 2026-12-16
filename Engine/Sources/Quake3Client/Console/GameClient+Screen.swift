// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The width of a small character on the 640 by 480 screen (`SMALLCHAR_WIDTH`, `q_shared.h`).
    static let smallCharacterWidth: Int32 = 8

    /// The height of a small character (`SMALLCHAR_HEIGHT`).
    static let smallCharacterHeight: Int32 = 16

    /// The size of a big character (`BIGCHAR_WIDTH` and `BIGCHAR_HEIGHT`).
    static let bigCharacterSize: Int32 = 16

    /// The version the console shows in its corner (`Q3_VERSION`, `q_shared.h`).
    static let versionText = "Q3 1.32b"

    /// The eight colours of colour codes `^0` to `^7` (`g_color_table`, `q_math.c`).
    static let colours: [SIMD4<Float>] = [
        [0, 0, 0, 1], [1, 0, 0, 1], [0, 1, 0, 1], [1, 1, 0, 1], [0, 0, 1, 1], [0, 1, 1, 1], [1, 0, 1, 1], [1, 1, 1, 1],
    ]

    /// Draws a frame: the user interface, the cgame and the console, as the state calls for (`SCR_UpdateScreen`,
    /// `cl_scrn.c`).
    ///
    /// - Throws: `EngineError` when a module fails.
    func updateScreen() throws(EngineError) { try updateScreen(calling: callModule) }

    /// Draws a frame, calling the modules through `call`; a module may ask for one while it runs, once.
    ///
    /// - Parameter call: Calls a module: the client's own machines, or one that is running a system call.
    /// - Throws: `EngineError.fatal(_:)` when frames nest more than once; `EngineError` when a module fails.
    func updateScreen(calling call: ModuleCaller) throws(EngineError) {
        guard isScreenReady else { return }
        screenDepth += 1
        guard screenDepth <= 2 else { throw .fatal("SCR_UpdateScreen: recursively called") }
        screenDepth = 1
        try drawScreenField(calling: call)
        renderer.endFrame()
        screenDepth = 0
        if let error = renderer.takeError() { throw error }
        // A native cgame's sound calls don't throw: an entity out of range stops the level here.
        if let error = sound.takeError() { throw error }
    }

    /// Draws the screen's contents for the state the client is in (`SCR_DrawScreenField`).
    ///
    /// - Parameter call: Calls a module.
    /// - Throws: `EngineError` when a module fails.
    private func drawScreenField(calling call: ModuleCaller) throws(EngineError) {
        renderer.beginFrame(stereoFrame: 0)
        if state != .active, configuration.width * 480 > configuration.height * 640 {
            renderer.setColour(Self.colours[0])
            renderer.drawStretchPicture(
                x: 0, y: 0, width: Float(configuration.width), height: Float(configuration.height),
                textureCoordinates: .zero, shader: whiteShader)
            renderer.setColour(nil)
        }
        // A user interface that is running a system call is out of its property, and still loaded.
        guard userInterface != nil || isUserInterfaceStarted else {
            return printDeveloper("draw screen without UI loaded\n")
        }
        let refresh = UserInterfaceExport.refresh.rawValue
        let connectScreen = UserInterfaceExport.drawConnectScreen.rawValue
        if try call(.userInterface, UserInterfaceExport.isFullscreen.rawValue, []) == 0 {
            switch state {
            case .cinematic: drawScreenCinematic()
            case .disconnected:
                sound.stopAllSounds()
                _ = try call(
                    .userInterface, UserInterfaceExport.setActiveMenu.rawValue, [UserInterfaceMenu.main.rawValue])
            case .connecting, .challenging, .connected:
                _ = try call(.userInterface, refresh, [realTime])
                _ = try call(.userInterface, connectScreen, [0])
            case .loading, .primed:
                try drawClientGame(calling: call)
                _ = try call(.userInterface, refresh, [realTime])
                _ = try call(.userInterface, connectScreen, [1])
            case .active:
                try drawClientGame(calling: call)
                drawDemoRecording()
            default: throw .fatal("SCR_DrawScreenField: bad cls.state")
            }
        }
        if keyCatchers.contains(.userInterface) { _ = try call(.userInterface, refresh, [realTime]) }
        drawConsole()
        drawDebugGraph()
    }

    /// Asks the cgame to draw the frame (`CL_CGameRendering`, `cl_cgame.c`).
    ///
    /// - Parameter call: Calls a module.
    /// - Throws: `EngineError` when the cgame fails.
    private func drawClientGame(calling call: ModuleCaller) throws(EngineError) {
        let isDemo: Int32 = connection.isPlayingDemo ? 1 : 0
        _ = try call(.clientGame, ClientGameExport.drawActiveFrame.rawValue, [level.serverTime, 0, isDemo])
    }

    /// Shows the name and size of the demo being recorded (`SCR_DrawDemoRecording`).
    private func drawDemoRecording() {
        guard let recording = connection.recording, !recording.isSinglePlayer else { return }
        let position = (try? files.position(in: recording.handle)) ?? 0
        let text = "RECORDING \(recording.name): \(position / 1024)k"
        drawString(
            x: 320 - Int32(text.gameBytes.count) * 4, y: 20, size: 8, text, colour: Self.colours[7], isForced: true)
    }

    /// Returns a rectangle on the 640 by 480 screen scaled to the real one (`SCR_AdjustFrom640`).
    ///
    /// - Parameter rectangle: The left, top, width and height.
    /// - Returns: The rectangle in pixels.
    func scaledFrom640(_ rectangle: SIMD4<Float>) -> SIMD4<Float> {
        let xScale = Float(Double(configuration.width) / 640.0)
        let yScale = Float(Double(configuration.height) / 480.0)
        return rectangle * SIMD4(xScale, yScale, xScale, yScale)
    }

    /// Draws a character of the console's font at a size on the 640 by 480 screen (`SCR_DrawChar`).
    ///
    /// - Parameters:
    ///   - x: The left.
    ///   - y: The top.
    ///   - size: The width and height.
    ///   - character: The character's byte; a space draws nothing.
    func drawCharacter(x: Int32, y: Int32, size: Float, _ character: UInt8) {
        guard character != 0x20, Float(y) >= -size else { return }
        let place = scaledFrom640(SIMD4(Float(x), Float(y), size, size))
        let row = Float(Double(character >> 4) * 0.0625)
        let column = Float(Double(character & 15) * 0.0625)
        renderer.drawStretchPicture(
            x: place.x, y: place.y, width: place.z, height: place.w,
            textureCoordinates: SIMD4(column, row, column + 0.0625, row + 0.0625), shader: characterShader)
    }

    /// Draws a small character, in pixels of the real screen (`SCR_DrawSmallChar`).
    ///
    /// - Parameters:
    ///   - x: The left in pixels.
    ///   - y: The top in pixels.
    ///   - character: The character's byte; a space draws nothing.
    func drawSmallCharacter(x: Int32, y: Int32, _ character: UInt8) {
        guard character != 0x20, y >= -Self.smallCharacterHeight else { return }
        let row = Float(Double(character >> 4) * 0.0625)
        let column = Float(Double(character & 15) * 0.0625)
        renderer.drawStretchPicture(
            x: Float(x), y: Float(y), width: Float(Self.smallCharacterWidth), height: Float(Self.smallCharacterHeight),
            textureCoordinates: SIMD4(column, row, column + 0.0625, row + 0.0625), shader: characterShader)
    }

    /// Draws text with a drop shadow, its colour codes changing the colour unless forced (`SCR_DrawStringExt`).
    ///
    /// - Parameters:
    ///   - x: The left on the 640 by 480 screen.
    ///   - y: The top.
    ///   - size: The characters' size.
    ///   - text: The text.
    ///   - colour: The colour; its alpha applies to colour codes too.
    ///   - isForced: A Boolean value that indicates whether colour codes are skipped without changing the colour.
    func drawString(x: Int32, y: Int32, size: Float, _ text: String, colour: SIMD4<Float>, isForced: Bool) {
        let bytes = Array(text.gameBytes)
        renderer.setColour(SIMD4(0, 0, 0, colour.w))
        var left = x
        forEachCharacter(bytes) { character in
            drawCharacter(x: left + 2, y: y + 2, size: size, character)
            left = Int32(truncatingLikeX86: Double(Float(left) + size))
        }
        left = x
        renderer.setColour(colour)
        forEachCharacter(bytes) { character in
            drawCharacter(x: left, y: y, size: size, character)
            left = Int32(truncatingLikeX86: Double(Float(left) + size))
        } colourCode: { code in
            if !isForced { renderer.setColour(Self.codeColour(code, alpha: colour.w)) }
        }
        renderer.setColour(nil)
    }

    /// Returns the colour of a colour code's digit, with an alpha (`ColorIndex`, `q_shared.h`).
    ///
    /// - Parameters:
    ///   - code: The byte after the `^`; only its lowest three bits above `0` count.
    ///   - alpha: The alpha.
    /// - Returns: The colour.
    static func codeColour(_ code: UInt8, alpha: Float) -> SIMD4<Float> {
        var colour = colours[Int(code &- 0x30) & 7]
        colour.w = alpha
        return colour
    }

    /// Calls `body` for each character of some text that isn't part of a colour code, and `colourCode` for each
    /// code's digit (`Q_IsColorString`).
    ///
    /// - Parameters:
    ///   - bytes: The text's bytes.
    ///   - body: Called with each character to draw.
    ///   - colourCode: Called with the byte after each `^`.
    func forEachCharacter(
        _ bytes: [UInt8], _ body: (UInt8) -> Void, colourCode: (UInt8) -> Void = { _ in }
    ) {
        var index = 0
        while index < bytes.count {
            if bytes[index] == 0x5E, index + 1 < bytes.count, bytes[index + 1] != 0x5E {
                colourCode(bytes[index + 1])
                index += 2
                continue
            }
            body(bytes[index])
            index += 1
        }
    }
}
