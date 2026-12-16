// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension TextStyle {
    /// Text in the big font, the default (`UI_BIGFONT`).
    static let bigFont = TextStyle(rawValue: 0x20)

    /// Text in the giant font (`UI_GIANTFONT`).
    static let giantFont = TextStyle(rawValue: 0x40)

    /// Text that is hidden every other 200 milliseconds (`UI_BLINK`).
    static let blink = TextStyle(rawValue: 0x1000)
}

/// The menus' text: the banner, proportional and fixed-width fonts (`ui_atoms.c`).
extension NativeUserInterface {
    /// The milliseconds of a pulse's step: `sin` is taken of the real time divided by it (`PULSE_DIVISOR`).
    static let pulseDivisor: Int32 = 75

    /// The milliseconds blinking text is shown and hidden for (`BLINK_DIVISOR`).
    static let blinkDivisor: Int32 = 200

    /// Returns the colour a fraction `t` of the way from `a` to `b`, each component clamped to 0…1
    /// (`UI_LerpColor`).
    ///
    /// - Parameters:
    ///   - a: The colour at 0.
    ///   - b: The colour at 1.
    ///   - t: How far between them.
    /// - Returns: The colour.
    static func interpolateColour(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: Float) -> SIMD4<Float> {
        var result = SIMD4<Float>()
        for index in 0..<4 {
            let value = a[index] + t * (b[index] - a[index])
            result[index] = value < 0 ? 0 : (value > 1 ? 1 : value)
        }
        return result
    }

    /// Draws capital letters in the banner font, aligned and with a shadow if asked (`UI_DrawBannerString`).
    ///
    /// ```swift
    /// drawBannerString(x: 320, y: 16, text: "MAIN MENU", style: .centre, colour: Self.colourWhite)
    /// ```
    ///
    /// - Parameters:
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top, in the layout.
    ///   - text: The text; only spaces and `A` to `Z` are drawn.
    ///   - style: The alignment, and ``TextStyle/dropShadow``.
    ///   - colour: The colour.
    func drawBannerString(x: Int32, y: Int32, text: String, style: TextStyle, colour: SIMD4<Float>) {
        let bytes = text.gameBytes
        var width: Int32 = 0
        for byte in bytes {
            if byte == UInt8(ascii: " ") {
                width += NativeClientGame.bannerSpace
            } else if (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) {
                width += NativeClientGame.bannerMap[Int(byte - UInt8(ascii: "A"))].2 + NativeClientGame.bannerGap
            }
        }
        width -= NativeClientGame.bannerGap
        var left = x
        switch style.rawValue & TextStyle.alignment.rawValue {
        case TextStyle.centre.rawValue: left -= width / 2
        case TextStyle.right.rawValue: left -= width
        default: break
        }
        if style.contains(.dropShadow) {
            drawBanner(x: left + 2, y: y + 2, bytes: bytes, colour: [0, 0, 0, colour.w])
        }
        drawBanner(x: left, y: y, bytes: bytes, colour: colour)
    }

    /// Draws text in the banner font from its left (`UI_DrawBannerString2`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top, in the layout.
    ///   - bytes: The text's bytes.
    ///   - colour: The colour.
    private func drawBanner(x: Int32, y: Int32, bytes: [UInt8], colour: SIMD4<Float>) {
        services.setColour(colour)
        var left = Float(x) * scale + bias
        let top = Float(y) * scale
        for byte in bytes {
            let character = byte & 127
            if character == UInt8(ascii: " ") {
                left += (Float(NativeClientGame.bannerSpace) + Float(NativeClientGame.bannerGap)) * scale
            } else if (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(character) {
                let entry = NativeClientGame.bannerMap[Int(character - UInt8(ascii: "A"))]
                let column = Float(entry.0) / 256
                let row = Float(entry.1) / 256
                let characterWidth = Float(entry.2) / 256
                let characterHeight = Float(NativeClientGame.bannerHeight) / 256
                let width = Float(entry.2) * scale
                let height = Float(NativeClientGame.bannerHeight) * scale
                services.drawStretchPicture(
                    x: left, y: top, width: width, height: height,
                    textureCoordinates: [column, row, column + characterWidth, row + characterHeight],
                    shader: media.bannerFont)
                left += width + Float(NativeClientGame.bannerGap) * scale
            }
        }
        services.setColour(nil)
    }

    /// Returns the size of proportional text in a style: three quarters for small text, else 1
    /// (`UI_ProportionalSizeScale`).
    ///
    /// - Parameter style: The style.
    /// - Returns: The scale.
    static func proportionalSizeScale(_ style: TextStyle) -> Float {
        style.contains(.smallFont) ? 0.75 : 1
    }

    /// Draws text in the proportional font, aligned and with the style's effects (`UI_DrawProportionalString`).
    ///
    /// Unlike the cgame's copy, inverse text is drawn at 70% of its colour.
    ///
    /// ```swift
    /// drawProportionalString(x: 320, y: 264, text: "SINGLE PLAYER", style: .centre, colour: Self.textNormal)
    /// ```
    ///
    /// - Parameters:
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top, in the layout.
    ///   - text: The text; colour codes are drawn as characters.
    ///   - style: The alignment, size and effects.
    ///   - colour: The colour.
    func drawProportionalString(x: Int32, y: Int32, text: String, style: TextStyle, colour: SIMD4<Float>) {
        let sizeScale = Self.proportionalSizeScale(style)
        var left = x
        switch style.rawValue & TextStyle.alignment.rawValue {
        case TextStyle.centre.rawValue:
            left -= Int32(truncating: Float(NativeClientGame.proportionalWidth(text)) * sizeScale) / 2
        case TextStyle.right.rawValue:
            left -= Int32(truncating: Float(NativeClientGame.proportionalWidth(text)) * sizeScale)
        default:
            break
        }
        let bytes = text.gameBytes
        let font = media.proportionalFont
        if style.contains(.dropShadow) {
            drawProportional(
                x: left + 2, y: y + 2, bytes: bytes, colour: [0, 0, 0, colour.w], scale: sizeScale, font: font)
        }
        if style.contains(.inverse) {
            let dimmed = SIMD4<Float>(colour.x * 0.7, colour.y * 0.7, colour.z * 0.7, colour.w)
            drawProportional(x: left, y: y, bytes: bytes, colour: dimmed, scale: sizeScale, font: font)
            return
        }
        if style.contains(.pulse) {
            drawProportional(x: left, y: y, bytes: bytes, colour: colour, scale: sizeScale, font: font)
            let glow = SIMD4<Float>(
                colour.x, colour.y, colour.z, 0.5 + 0.5 * GameMath.sine(Float(realTime / Self.pulseDivisor)))
            drawProportional(
                x: left, y: y, bytes: bytes, colour: glow, scale: sizeScale, font: media.proportionalGlow)
            return
        }
        drawProportional(x: left, y: y, bytes: bytes, colour: colour, scale: sizeScale, font: font)
    }

    /// Draws text in a proportional font from its left (`UI_DrawProportionalString2`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top, in the layout.
    ///   - bytes: The text's bytes.
    ///   - colour: The colour.
    ///   - sizeScale: The size, 1 for full size.
    ///   - font: The font's shader.
    private func drawProportional(
        x: Int32, y: Int32, bytes: [UInt8], colour: SIMD4<Float>, scale sizeScale: Float, font: Int32
    ) {
        services.setColour(colour)
        var left = Float(x) * scale + bias
        let top = Float(y) * scale
        var width: Float = 0
        for byte in bytes {
            let character = Int(byte & 127)
            let entry = NativeClientGame.proportionalMap[character]
            if character == Int(UInt8(ascii: " ")) {
                width = Float(NativeClientGame.proportionalSpace) * scale * sizeScale
            } else if entry.2 != -1 {
                let column = Float(entry.0) / 256
                let row = Float(entry.1) / 256
                let characterWidth = Float(entry.2) / 256
                let characterHeight = Float(NativeClientGame.proportionalHeight) / 256
                width = Float(entry.2) * scale * sizeScale
                let height = Float(NativeClientGame.proportionalHeight) * scale * sizeScale
                services.drawStretchPicture(
                    x: left, y: top, width: width, height: height,
                    textureCoordinates: [column, row, column + characterWidth, row + characterHeight], shader: font)
            }
            // A character without a glyph moves by the last one's width, as id's `aw` is kept between them.
            left += width + Float(NativeClientGame.proportionalGap) * scale * sizeScale
        }
        services.setColour(nil)
    }

    /// Draws proportional text in lines no wider than `maximumWidth`, cut at spaces
    /// (`UI_DrawProportionalString_AutoWrapped`).
    ///
    /// A word wider than a line overflows it. The text is cut to id's 1,024-byte buffer first.
    ///
    /// - Parameters:
    ///   - x: Where each line is aligned, in the layout.
    ///   - y: The first line's top.
    ///   - maximumWidth: The widest a line may be, in the layout.
    ///   - lineStep: The distance from one line's top to the next.
    ///   - text: The text.
    ///   - style: The alignment, size and effects.
    ///   - colour: The colour.
    func drawProportionalWrapped(
        x: Int32, y: Int32, maximumWidth: Int32, lineStep: Int32, text: String, style: TextStyle,
        colour: SIMD4<Float>
    ) {
        var bytes = Array(text.gameBytes.prefix(Self.stringCapacity - 1))
        guard !bytes.isEmpty else { return }
        let sizeScale = Self.proportionalSizeScale(style)
        bytes.append(0)
        func line(_ range: Range<Int>) -> String {
            String(gameBytes: bytes[range].prefix { $0 != 0 })
        }
        var top = y
        var start = 0
        var cut = 0
        var end = 0
        while true {
            // id reads past its buffer's end when the text ends with a space; this stops at the end.
            repeat { end = min(end + 1, bytes.count - 1) } while bytes[end] != UInt8(ascii: " ") && bytes[end] != 0
            let ending = bytes[end]
            let width = Int32(truncating: Float(NativeClientGame.proportionalWidth(line(start..<end))) * sizeScale)
            if width > maximumWidth {
                if start == cut { cut = end }
                bytes[cut] = 0
                drawProportionalString(x: x, y: top, text: line(start..<cut), style: style, colour: colour)
                top += lineStep
                if ending == 0 {
                    cut += 1
                    if cut < bytes.count, bytes[cut] != 0 {
                        drawProportionalString(
                            x: x, y: top, text: line(cut..<bytes.count), style: style, colour: colour)
                    }
                    break
                }
                cut += 1
                start = cut
                end = cut
            } else {
                cut = end
                if ending == 0 {
                    drawProportionalString(x: x, y: top, text: line(start..<end), style: style, colour: colour)
                    break
                }
            }
        }
    }
}
