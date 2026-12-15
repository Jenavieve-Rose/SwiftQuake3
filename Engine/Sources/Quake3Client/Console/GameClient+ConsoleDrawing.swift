// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The player's movement type during the intermission, when notify lines show over menus (`PM_INTERMISSION`).
    static let intermissionType: Int32 = 5

    /// Draws the console, or the notify lines and chat line over the game (`Con_DrawConsole`, `cl_console.c`).
    func drawConsole() {
        if state == .disconnected, !keyCatchers.contains(.userInterface), !keyCatchers.contains(.game) {
            return drawSolidConsole(fraction: 1)
        }
        if console.displayFraction != 0 {
            drawSolidConsole(fraction: console.displayFraction)
        } else if state == .active {
            drawNotify()
        }
    }

    /// Draws the last lines printed, for `con_notifytime` seconds each, and the chat line (`Con_DrawNotify`).
    private func drawNotify() {
        var colour = 7
        renderer.setColour(Self.colours[colour])
        var top: Int32 = 0
        let isCaught = keyCatchers.contains(.userInterface) || keyCatchers.contains(.game)
        for line in max(console.current - GameConsole.notifyCount + 1, 0)...max(console.current, 0) {
            let time = console.times[line % GameConsole.notifyCount]
            guard time != 0, Float(realTime &- time) <= variables.number("con_notifytime") * 1000 else { continue }
            if level.snapshot.player.movementType != Self.intermissionType, isCaught { continue }
            for (column, cell) in console.line(line).enumerated() where cell & 0xff != 0x20 {
                let cellColour = Int(cell >> 8) & 7
                if cellColour != colour {
                    colour = cellColour
                    renderer.setColour(Self.colours[colour])
                }
                let left = variables.integer("cl_conXOffset") &+ Int32(console.horizontalAdjust)
                drawSmallCharacter(
                    x: left &+ Int32(column + 1) * Self.smallCharacterWidth, y: top, UInt8(truncatingIfNeeded: cell))
            }
            top += Self.smallCharacterHeight
        }
        renderer.setColour(nil)
        guard !isCaught, keyCatchers.contains(.message) else { return }
        let skip: Int32 = isTeamChat ? 11 : 5
        drawString(
            x: 8, y: top, size: Float(Self.bigCharacterSize), isTeamChat ? "say_team:" : "say:",
            colour: SIMD4(1, 1, 1, 1), isForced: false)
        drawField(&chatField, x: skip * Self.bigCharacterSize, y: top, size: Self.bigCharacterSize)
    }

    /// Draws the console down to a fraction of the screen: its background, the version, the text and the line
    /// typed (`Con_DrawSolidConsole`).
    ///
    /// - Parameter fraction: How far down it reaches, from 0 to 1.
    private func drawSolidConsole(fraction: Float) {
        let height = configuration.height
        var lines = Int32(truncatingLikeX86: Double(Float(height) * fraction))
        guard lines > 0 else { return }
        lines = min(lines, height)
        console.horizontalAdjust = scaledFrom640(.zero).x
        var y = Int32(truncatingLikeX86: Double(fraction * 480 - 2))
        if y < 1 {
            y = 0
        } else {
            let place = scaledFrom640(SIMD4(0, 0, 640, Float(y)))
            renderer.drawStretchPicture(
                x: place.x, y: place.y, width: place.z, height: place.w, textureCoordinates: SIMD4(0, 0, 1, 1),
                shader: consoleShader)
        }
        renderer.setColour(SIMD4(1, 0, 0, 1))
        let bar = scaledFrom640(SIMD4(0, Float(y), 640, 2))
        renderer.drawStretchPicture(
            x: bar.x, y: bar.y, width: bar.z, height: bar.w, textureCoordinates: .zero, shader: whiteShader)
        renderer.setColour(nil)
        renderer.setColour(Self.colours[1])
        let version = Array(Self.versionText.gameBytes)
        for (index, character) in version.enumerated() {
            drawSmallCharacter(
                x: configuration.width - Int32(version.count - index) * Self.smallCharacterWidth,
                y: lines - (Self.smallCharacterHeight + Self.smallCharacterHeight / 2), character)
        }
        console.visibleLines = lines
        var rows = (lines - Self.smallCharacterWidth) / Self.smallCharacterWidth
        y = lines - Self.smallCharacterHeight * 3
        let left = Int32(truncatingLikeX86: Double(console.horizontalAdjust))
        if console.display != console.current {
            renderer.setColour(Self.colours[1])
            for column in stride(from: 0, to: GameConsole.lineWidth, by: 4) {
                drawSmallCharacter(x: left + Int32(column + 1) * Self.smallCharacterWidth, y: y, 0x5E)
            }
            y -= Self.smallCharacterHeight
            rows -= 1
        }
        var row = console.display
        if console.column == 0 { row -= 1 }
        var colour = 7
        renderer.setColour(Self.colours[colour])
        var count: Int32 = 0
        while count < rows, row >= 0 {
            if console.current - row < GameConsole.lineCount {
                for (column, cell) in console.line(row).enumerated() where cell & 0xff != 0x20 {
                    let cellColour = Int(cell >> 8) & 7
                    if cellColour != colour {
                        colour = cellColour
                        renderer.setColour(Self.colours[colour])
                    }
                    drawSmallCharacter(
                        x: left + Int32(column + 1) * Self.smallCharacterWidth, y: y, UInt8(truncatingIfNeeded: cell))
                }
            }
            count += 1
            y -= Self.smallCharacterHeight
            row -= 1
        }
        drawInput()
        renderer.setColour(nil)
    }

    /// Draws the line being typed on the console (`Con_DrawInput`).
    private func drawInput() {
        guard state == .disconnected || keyCatchers.contains(.console) else { return }
        let y = console.visibleLines - Self.smallCharacterHeight * 2
        let left = Int32(truncatingLikeX86: Double(console.horizontalAdjust))
        renderer.setColour(SIMD4(1, 1, 1, 1))
        drawSmallCharacter(x: left + Self.smallCharacterWidth, y: y, 0x5D)
        drawField(&consoleField, x: left + 2 * Self.smallCharacterWidth, y: y, size: Self.smallCharacterWidth)
    }

    /// Draws an edit field's visible text and its blinking cursor (`Field_VariableSizeDraw`, `cl_keys.c`).
    ///
    /// - Parameters:
    ///   - field: The field; its scroll moves back when the text got shorter.
    ///   - x: The left: in pixels for small characters, on the 640 by 480 screen for big ones.
    ///   - y: The top.
    ///   - size: ``smallCharacterWidth`` or ``bigCharacterSize``.
    private func drawField(_ field: inout EditField, x: Int32, y: Int32, size: Int32) {
        let start = field.scrollToShowEnd()
        let bytes = Array(field.text.gameBytes)
        let shown = Array((bytes + [0]).dropFirst(start).prefix(field.visibleWidth).prefix { $0 != 0 })
        let text = String(gameBytes: shown)
        if size == Self.smallCharacterWidth {
            renderer.setColour(SIMD4(1, 1, 1, 1))
            var left = x
            forEachCharacter(shown) { character in
                drawSmallCharacter(x: left, y: y, character)
                left += Self.smallCharacterWidth
            } colourCode: { code in
                renderer.setColour(Self.codeColour(code, alpha: 1))
            }
            renderer.setColour(nil)
        } else {
            drawString(x: x, y: y, size: Float(size), text, colour: SIMD4(1, 1, 1, 1), isForced: false)
        }
        guard (realTime >> 8) & 1 == 0 else { return }
        let cursor: UInt8 = isOverstriking ? 11 : 10
        var printable = 0
        forEachCharacter(shown) { _ in printable += 1 }
        let drawLength = min(field.visibleWidth, bytes.count + 1 - start)
        let offset = Int32(field.cursor - start - (drawLength - (printable + 1)))
        if size == Self.smallCharacterWidth {
            drawSmallCharacter(x: x + offset * size, y: y, cursor)
        } else {
            drawString(
                x: x + offset * size, y: y, size: Float(size), String(gameBytes: [cursor]), colour: SIMD4(1, 1, 1, 1),
                isForced: false)
        }
    }

    /// Draws the graph of `debuggraph`, `timegraph` or `cl_debugMove` along the bottom (`SCR_DrawDebugGraph`).
    func drawDebugGraph() {
        guard
            variables.integer("debuggraph") != 0 || variables.integer("timegraph") != 0
                || variables.integer("cl_debugMove") != 0
        else { return }
        let width = configuration.width
        let bottom = configuration.height
        let height = variables.integer("graphheight")
        renderer.setColour(Self.colours[0])
        renderer.drawStretchPicture(
            x: 0, y: Float(bottom - height), width: Float(width), height: Float(height), textureCoordinates: .zero,
            shader: whiteShader)
        renderer.setColour(nil)
        guard height != 0 else { return }
        for column in 0..<width {
            var value = graphValues[Int((graphPosition - 1 - column + 1024) & 1023)]
            value = value * Float(variables.integer("graphscale")) + Float(variables.integer("graphshift"))
            if value < 0 { value += Float(height * (1 + Int32(truncatingLikeX86: Double(-value / Float(height))))) }
            let bar = Int32(truncatingLikeX86: Double(value)) % height
            renderer.drawStretchPicture(
                x: Float(width - 1 - column), y: Float(bottom - bar), width: 1, height: Float(bar),
                textureCoordinates: .zero, shader: whiteShader)
        }
    }

    /// Adds a value to the debug graph (`SCR_DebugGraph`).
    ///
    /// - Parameter value: The value, in the graph's pixels before `graphscale` and `graphshift`.
    func addGraphValue(_ value: Float) {
        graphValues[Int(graphPosition & 1023)] = value
        graphPosition = (graphPosition + 1) & 1023
    }
}
