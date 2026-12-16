// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The menus' fixed-width text: the small, big and giant fonts of `gfx/2d/bigchars` (`ui_atoms.c`).
extension NativeUserInterface {
    /// Draws text in the fixed-width font, aligned and with the style's size and effects (`UI_DrawString`).
    ///
    /// ```swift
    /// drawString(x: 0, y: 0, text: "(320,240)", style: .smallFont, colour: Self.colourRed)
    /// ```
    ///
    /// - Parameters:
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top, in the layout.
    ///   - text: The text; colour codes change the colour and are not drawn.
    ///   - style: The alignment, size and effects.
    ///   - colour: The colour.
    func drawString(x: Int32, y: Int32, text: String, style: TextStyle, colour: SIMD4<Float>) {
        if style.contains(.blink), (realTime / Self.blinkDivisor) & 1 != 0 { return }
        let width: Int32
        let height: Int32
        if style.contains(.smallFont) {
            width = NativeClientGame.smallCharacterWidth
            height = NativeClientGame.smallCharacterHeight
        } else if style.contains(.giantFont) {
            width = NativeClientGame.giantCharacterWidth
            height = NativeClientGame.giantCharacterHeight
        } else {
            width = NativeClientGame.bigCharacterSize
            height = NativeClientGame.bigCharacterSize
        }
        var drawColour = colour
        if style.contains(.pulse) {
            let lowlight = colour * 0.8
            drawColour = Self.interpolateColour(
                colour, lowlight, 0.5 + 0.5 * GameMath.sine(Float(realTime / Self.pulseDivisor)))
        }
        let bytes = text.gameBytes
        var left = x
        switch style.rawValue & TextStyle.alignment.rawValue {
        case TextStyle.centre.rawValue: left -= Int32(bytes.count) * width / 2
        case TextStyle.right.rawValue: left -= Int32(bytes.count) * width
        default: break
        }
        if style.contains(.dropShadow) {
            drawFixed(
                x: left + 2, y: y + 2, bytes: bytes, colour: [0, 0, 0, drawColour.w], width: width, height: height)
        }
        drawFixed(x: left, y: y, bytes: bytes, colour: drawColour, width: width, height: height)
    }

    /// Draws text in the fixed-width font from its left, following its colour codes (`UI_DrawString2`).
    ///
    /// id's `char` is signed in the bytecode, so a byte from 128 up picks a row above the font's first; the
    /// texture coordinates are negative, as in the original.
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top, in the layout.
    ///   - bytes: The text's bytes.
    ///   - colour: The colour.
    ///   - width: Each character's width, in the layout.
    ///   - height: Each character's height.
    private func drawFixed(x: Int32, y: Int32, bytes: [UInt8], colour: SIMD4<Float>, width: Int32, height: Int32) {
        guard y >= -height else { return }
        services.setColour(colour)
        var left = Float(x) * scale + bias
        let top = Float(y) * scale
        let characterWidth = Float(width) * scale
        let characterHeight = Float(height) * scale
        var index = 0
        while index < bytes.count, bytes[index] != 0 {
            if NativeClientGame.isColourCode(bytes, at: index) {
                var code = NativeClientGame.colourTable[Int((Int32(bytes[index + 1]) - 48) & 7)]
                code.w = colour.w
                services.setColour(code)
                index += 2
                continue
            }
            let character = Int32(Int8(bitPattern: bytes[index]))
            if character != Int32(UInt8(ascii: " ")) {
                let row = Float(character >> 4) * 0.0625
                let column = Float(character & 15) * 0.0625
                services.drawStretchPicture(
                    x: left, y: top, width: characterWidth, height: characterHeight,
                    textureCoordinates: [column, row, column + 0.0625, row + 0.0625], shader: media.characters)
            }
            left += characterWidth
            index += 1
        }
        services.setColour(nil)
    }

    /// Draws one character in the fixed-width font (`UI_DrawChar`).
    ///
    /// - Parameters:
    ///   - x: Where it is aligned, in the layout.
    ///   - y: The top, in the layout.
    ///   - character: The character's byte; only its low 8 bits are kept, as id's `char` keeps them.
    ///   - style: The alignment, size and effects.
    ///   - colour: The colour.
    func drawCharacter(x: Int32, y: Int32, character: Int32, style: TextStyle, colour: SIMD4<Float>) {
        let byte = UInt8(truncatingIfNeeded: character)
        drawString(x: x, y: y, text: String(gameBytes: byte == 0 ? [] : [byte]), style: style, colour: colour)
    }
}
