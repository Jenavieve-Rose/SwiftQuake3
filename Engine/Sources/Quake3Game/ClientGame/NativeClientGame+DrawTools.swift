// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Returns a rectangle of the 640 × 480 layout in the window's pixels (`CG_AdjustFrom640`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    /// - Returns: The rectangle in pixels.
    func adjusted(
        x: Float, y: Float, width: Float, height: Float
    ) -> (x: Float, y: Float, width: Float, height: Float) {
        (x * level.screenXScale, y * level.screenYScale, width * level.screenXScale, height * level.screenYScale)
    }

    /// Fills a rectangle of the layout with a colour (`CG_FillRect`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - colour: The colour, or `nil` for white.
    func fillRectangle(x: Float, y: Float, width: Float, height: Float, colour: SIMD4<Float>?) {
        services.setColour(colour)
        let box = adjusted(x: x, y: y, width: width, height: height)
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height, textureCoordinates: .zero,
            shader: level.media.shaders.whiteShader)
        services.setColour(nil)
    }

    /// Draws the left and right edges of a rectangle of the layout in the current colour (`CG_DrawSides`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - size: The edges' thickness in the layout.
    func drawSides(x: Float, y: Float, width: Float, height: Float, size: Float) {
        let box = adjusted(x: x, y: y, width: width, height: height)
        let thickness = size * level.screenXScale
        let white = level.media.shaders.whiteShader
        services.drawStretchPicture(
            x: box.x, y: box.y, width: thickness, height: box.height, textureCoordinates: .zero, shader: white)
        services.drawStretchPicture(
            x: box.x + box.width - thickness, y: box.y, width: thickness, height: box.height,
            textureCoordinates: .zero, shader: white)
    }

    /// Draws the top and bottom edges of a rectangle of the layout in the current colour (`CG_DrawTopBottom`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - size: The edges' thickness in the layout.
    func drawTopBottom(x: Float, y: Float, width: Float, height: Float, size: Float) {
        let box = adjusted(x: x, y: y, width: width, height: height)
        let thickness = size * level.screenYScale
        let white = level.media.shaders.whiteShader
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: thickness, textureCoordinates: .zero, shader: white)
        services.drawStretchPicture(
            x: box.x, y: box.y + box.height - thickness, width: box.width, height: thickness,
            textureCoordinates: .zero, shader: white)
    }

    /// Draws the outline of a rectangle of the layout (`CG_DrawRect`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - size: The outline's thickness.
    ///   - colour: The colour, or `nil` for white.
    func drawRectangle(x: Float, y: Float, width: Float, height: Float, size: Float, colour: SIMD4<Float>?) {
        services.setColour(colour)
        drawTopBottom(x: x, y: y, width: width, height: height, size: size)
        drawSides(x: x, y: y, width: width, height: height, size: size)
        services.setColour(nil)
    }

    /// Draws a whole shader over a rectangle of the layout (`CG_DrawPic`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - shader: The shader.
    func drawPicture(x: Float, y: Float, width: Float, height: Float, shader: Int32) {
        let box = adjusted(x: x, y: y, width: width, height: height)
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height, textureCoordinates: [0, 0, 1, 1],
            shader: shader)
    }

    /// Draws a character of the big font, of 16 × 16 characters, unless it is a space (`CG_DrawChar`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - width: The width in the layout.
    ///   - height: The height in the layout.
    ///   - character: The character's byte; only its low eight bits count.
    func drawCharacter(x: Int32, y: Int32, width: Int32, height: Int32, character: Int32) {
        let code = character & 255
        if code == Int32(UInt8(ascii: " ")) { return }
        let box = adjusted(x: Float(x), y: Float(y), width: Float(width), height: Float(height))
        let row = Float(code >> 4) * 0.0625
        let column = Float(code & 15) * 0.0625
        let size: Float = 0.0625
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height,
            textureCoordinates: [column, row, column + size, row + size], shader: level.media.shaders.charactersShader)
    }

    /// Draws text in the big font's characters, with colour codes and a shadow if asked (`CG_DrawStringExt`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text.
    ///   - colour: The colour; its alpha is kept for colour codes.
    ///   - isColourForced: Whether colour codes are ignored.
    ///   - hasShadow: Whether a black copy is drawn 2 down and to the right first.
    ///   - characterWidth: The width of each character.
    ///   - characterHeight: The height of each character.
    ///   - maximumCount: The most characters drawn, or 0 for no limit.
    func drawString(
        x: Int32, y: Int32, text: String, colour: SIMD4<Float>, isColourForced: Bool, hasShadow: Bool,
        characterWidth: Int32, characterHeight: Int32, maximumCount: Int32
    ) {
        let limit = maximumCount <= 0 ? 32_767 : maximumCount
        let bytes = text.gameBytes
        if hasShadow {
            services.setColour([0, 0, 0, colour.w])
            var left = x
            var count: Int32 = 0
            var index = 0
            while index < bytes.count, count < limit {
                if Self.isColourCode(bytes, at: index) {
                    index += 2
                    continue
                }
                drawCharacter(
                    x: left + 2, y: y + 2, width: characterWidth, height: characterHeight,
                    character: Int32(bytes[index]))
                count += 1
                left += characterWidth
                index += 1
            }
        }
        var left = x
        var count: Int32 = 0
        var index = 0
        services.setColour(colour)
        while index < bytes.count, count < limit {
            if Self.isColourCode(bytes, at: index) {
                if !isColourForced {
                    var code = Self.colourTable[Int((bytes[index + 1] &- UInt8(ascii: "0")) & 7)]
                    code.w = colour.w
                    services.setColour(code)
                }
                index += 2
                continue
            }
            drawCharacter(x: left, y: y, width: characterWidth, height: characterHeight, character: Int32(bytes[index]))
            left += characterWidth
            count += 1
            index += 1
        }
        services.setColour(nil)
    }

    /// Draws text in big characters with a shadow, white at an alpha (`CG_DrawBigString`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text, with colour codes.
    ///   - alpha: The alpha, from 0 to 1.
    func drawBigString(x: Int32, y: Int32, text: String, alpha: Float) {
        drawString(
            x: x, y: y, text: text, colour: [1, 1, 1, alpha], isColourForced: false, hasShadow: true,
            characterWidth: Self.bigCharacterSize, characterHeight: Self.bigCharacterSize, maximumCount: 0)
    }

    /// Draws text in big characters with a shadow, in one colour (`CG_DrawBigStringColor`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text; its colour codes are skipped.
    ///   - colour: The colour.
    func drawBigString(x: Int32, y: Int32, text: String, colour: SIMD4<Float>) {
        drawString(
            x: x, y: y, text: text, colour: colour, isColourForced: true, hasShadow: true,
            characterWidth: Self.bigCharacterSize, characterHeight: Self.bigCharacterSize, maximumCount: 0)
    }

    /// Draws text in small characters, white at an alpha (`CG_DrawSmallString`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text, with colour codes.
    ///   - alpha: The alpha, from 0 to 1.
    func drawSmallString(x: Int32, y: Int32, text: String, alpha: Float) {
        drawString(
            x: x, y: y, text: text, colour: [1, 1, 1, alpha], isColourForced: false, hasShadow: false,
            characterWidth: Self.smallCharacterWidth, characterHeight: Self.smallCharacterHeight, maximumCount: 0)
    }

    /// Draws text in small characters, in one colour (`CG_DrawSmallStringColor`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text; its colour codes are skipped.
    ///   - colour: The colour.
    func drawSmallString(x: Int32, y: Int32, text: String, colour: SIMD4<Float>) {
        drawString(
            x: x, y: y, text: text, colour: colour, isColourForced: true, hasShadow: false,
            characterWidth: Self.smallCharacterWidth, characterHeight: Self.smallCharacterHeight, maximumCount: 0)
    }

    /// Returns the number of characters drawn for some text, colour codes left out (`CG_DrawStrlen`).
    ///
    /// - Parameter text: The text.
    /// - Returns: The count.
    static func drawnLength(_ text: String) -> Int32 { Int32(text.printedLength) }

    /// Returns `true` if a colour code starts at `index`; otherwise, `false` (`Q_IsColorString`, `q_shared.h`).
    ///
    /// - Parameters:
    ///   - bytes: The text.
    ///   - index: A position in the text.
    /// - Returns: `true` for `^` followed by a byte other than `^` or the end.
    static func isColourCode(_ bytes: [UInt8], at index: Int) -> Bool {
        let escape = UInt8(ascii: "^")
        return bytes[index] == escape && index + 1 < bytes.count && bytes[index + 1] != escape
    }

    /// The eight colours of colour codes `^0` to `^7` (`g_color_table`, `q_math.c`).
    static let colourTable: [SIMD4<Float>] = [
        [0, 0, 0, 1], [1, 0, 0, 1], [0, 1, 0, 1], [1, 1, 0, 1], [0, 0, 1, 1], [0, 1, 1, 1], [1, 0, 1, 1], [1, 1, 1, 1],
    ]

    /// The width of a small character in the layout (`SMALLCHAR_WIDTH`, `q_shared.h`).
    static let smallCharacterWidth: Int32 = 8

    /// The height of a small character in the layout (`SMALLCHAR_HEIGHT`, `q_shared.h`).
    static let smallCharacterHeight: Int32 = 16

    /// The width and height of a big character in the layout (`BIGCHAR_WIDTH`, `q_shared.h`).
    static let bigCharacterSize: Int32 = 16

    /// The width of a giant character in the layout (`GIANTCHAR_WIDTH`, `q_shared.h`).
    static let giantCharacterWidth: Int32 = 32

    /// The height of a giant character in the layout (`GIANTCHAR_HEIGHT`, `q_shared.h`).
    static let giantCharacterHeight: Int32 = 48
}
