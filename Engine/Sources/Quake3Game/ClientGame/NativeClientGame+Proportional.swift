// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A way of drawing text in the proportional fonts: its alignment and effects (the `UI_` flags, `q_shared.h`).
///
/// The low three bits are the alignment; the rest are flags that combine.
///
/// ```swift
/// drawProportionalString(x: 320, y: 96, text: "Loading...", style: [.centre, .smallFont, .dropShadow],
///     colour: [1, 1, 1, 1])
/// ```
struct TextStyle: OptionSet, Sendable {
    /// The style's bits, as id's flags.
    let rawValue: Int32

    /// Text centred on `x` (`UI_CENTER`).
    static let centre = TextStyle(rawValue: 0x1)

    /// Text that ends at `x` (`UI_RIGHT`).
    static let right = TextStyle(rawValue: 0x2)

    /// The bits of the alignment (`UI_FORMATMASK`).
    static let alignment = TextStyle(rawValue: 0x7)

    /// Text at three quarters of its size (`UI_SMALLFONT`).
    static let smallFont = TextStyle(rawValue: 0x10)

    /// Text with a black copy 2 down and to the right (`UI_DROPSHADOW`).
    static let dropShadow = TextStyle(rawValue: 0x800)

    /// Text at 80% of its colour (`UI_INVERSE`).
    static let inverse = TextStyle(rawValue: 0x2000)

    /// Text with a pulsing glow (`UI_PULSE`).
    static let pulse = TextStyle(rawValue: 0x4000)
}

extension NativeClientGame {
    /// Draws text in the proportional font, aligned and with the style's effects (`UI_DrawProportionalString`,
    /// `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text; colour codes are drawn as characters.
    ///   - style: The alignment and effects.
    ///   - colour: The colour.
    func drawProportionalString(x: Int32, y: Int32, text: String, style: TextStyle, colour: SIMD4<Float>) {
        let scale: Float = style.contains(.smallFont) ? 0.75 : 1
        var left = x
        switch style.rawValue & TextStyle.alignment.rawValue {
        case TextStyle.centre.rawValue:
            left -= Int32(truncating: Float(Self.proportionalWidth(text)) * scale) / 2
        case TextStyle.right.rawValue:
            left -= Int32(truncating: Float(Self.proportionalWidth(text)) * scale)
        default:
            break
        }
        let font = level.media.shaders.proportionalCharactersShader
        if style.contains(.dropShadow) {
            drawProportional(x: left + 2, y: y + 2, text: text, colour: [0, 0, 0, colour.w], scale: scale, font: font)
        }
        if style.contains(.inverse) {
            let dimmed = SIMD4<Float>(colour.x * 0.8, colour.y * 0.8, colour.z * 0.8, colour.w)
            drawProportional(x: left, y: y, text: text, colour: dimmed, scale: scale, font: font)
            return
        }
        if style.contains(.pulse) {
            drawProportional(x: left, y: y, text: text, colour: colour, scale: scale, font: font)
            let glow = SIMD4<Float>(
                colour.x, colour.y, colour.z, 0.5 + 0.5 * GameMath.sine(Float(view.time / Self.pulseDivisor)))
            drawProportional(
                x: left, y: y, text: text, colour: glow, scale: scale, font: level.media.shaders.proportionalGlowShader)
            return
        }
        drawProportional(x: left, y: y, text: text, colour: colour, scale: scale, font: font)
    }

    /// Returns the width of text in the proportional font at full size (`UI_ProportionalStringWidth`).
    ///
    /// - Parameter text: The text.
    /// - Returns: The width in the layout.
    static func proportionalWidth(_ text: String) -> Int32 {
        var width: Int32 = 0
        for byte in text.gameBytes {
            let characterWidth = proportionalMap[Int(byte & 127)].2
            if characterWidth != -1 {
                width += characterWidth + Self.proportionalGap
            }
        }
        return width - Self.proportionalGap
    }

    /// Draws text in a proportional font from its left (`UI_DrawProportionalString2`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text.
    ///   - colour: The colour.
    ///   - scale: The size, 1 for full size.
    ///   - font: The font's shader.
    private func drawProportional(x: Int32, y: Int32, text: String, colour: SIMD4<Float>, scale: Float, font: Int32) {
        services.setColour(colour)
        var left = Float(x) * level.screenXScale + level.screenXBias
        let top = Float(y) * level.screenXScale
        for byte in text.gameBytes {
            let character = Int(byte & 127)
            let entry = Self.proportionalMap[character]
            var width: Float = 0
            if character == Int(UInt8(ascii: " ")) {
                width = Float(Self.proportionalSpace) * level.screenXScale * scale
            } else if entry.2 != -1 {
                let column = Float(entry.0) / 256
                let row = Float(entry.1) / 256
                let characterWidth = Float(entry.2) / 256
                let characterHeight = Float(Self.proportionalHeight) / 256
                width = Float(entry.2) * level.screenXScale * scale
                let height = Float(Self.proportionalHeight) * level.screenXScale * scale
                services.drawStretchPicture(
                    x: left, y: top, width: width, height: height,
                    textureCoordinates: [column, row, column + characterWidth, row + characterHeight], shader: font)
            }
            left += width + Float(Self.proportionalGap) * level.screenXScale * scale
        }
        services.setColour(nil)
    }

    /// Draws capital letters in the big banner font, aligned and with a shadow if asked (`UI_DrawBannerString`).
    ///
    /// - Parameters:
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text; only spaces and `A` to `Z` are drawn.
    ///   - style: The alignment, and ``TextStyle/dropShadow``.
    ///   - colour: The colour.
    func drawBannerString(x: Int32, y: Int32, text: String, style: TextStyle, colour: SIMD4<Float>) {
        var width: Int32 = 0
        for byte in text.gameBytes {
            if byte == UInt8(ascii: " ") {
                width += Self.bannerSpace
            } else if (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) {
                width += Self.bannerMap[Int(byte - UInt8(ascii: "A"))].2 + Self.bannerGap
            }
        }
        width -= Self.bannerGap
        var left = x
        switch style.rawValue & TextStyle.alignment.rawValue {
        case TextStyle.centre.rawValue: left -= width / 2
        case TextStyle.right.rawValue: left -= width
        default: break
        }
        if style.contains(.dropShadow) {
            drawBanner(x: left + 2, y: y + 2, text: text, colour: [0, 0, 0, colour.w])
        }
        drawBanner(x: left, y: y, text: text, colour: colour)
    }

    /// Draws capital letters in the banner font from their left (`UI_DrawBannerString2`, `cg_drawtools.c`).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text.
    ///   - colour: The colour.
    private func drawBanner(x: Int32, y: Int32, text: String, colour: SIMD4<Float>) {
        services.setColour(colour)
        var left = Float(x) * level.screenXScale + level.screenXBias
        let top = Float(y) * level.screenXScale
        for byte in text.gameBytes {
            let character = byte & 127
            if character == UInt8(ascii: " ") {
                left += (Float(Self.bannerSpace) + Float(Self.bannerGap)) * level.screenXScale
            } else if (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(character) {
                let entry = Self.bannerMap[Int(character - UInt8(ascii: "A"))]
                let column = Float(entry.0) / 256
                let row = Float(entry.1) / 256
                let characterWidth = Float(entry.2) / 256
                let characterHeight = Float(Self.bannerHeight) / 256
                let width = Float(entry.2) * level.screenXScale
                let height = Float(Self.bannerHeight) * level.screenXScale
                services.drawStretchPicture(
                    x: left, y: top, width: width, height: height,
                    textureCoordinates: [column, row, column + characterWidth, row + characterHeight],
                    shader: level.media.shaders.proportionalBigShader)
                left += width + Float(Self.bannerGap) * level.screenXScale
            }
        }
        services.setColour(nil)
    }

    /// The gap between proportional characters (`PROP_GAP_WIDTH`, `q_shared.h`).
    static let proportionalGap: Int32 = 3

    /// The width of a proportional space (`PROP_SPACE_WIDTH`, `q_shared.h`).
    static let proportionalSpace: Int32 = 8

    /// The height of proportional characters (`PROP_HEIGHT`, `q_shared.h`).
    static let proportionalHeight: Int32 = 27

    /// The divisor of the level time in the pulse's sine (`PULSE_DIVISOR`, `q_shared.h`).
    static let pulseDivisor: Int32 = 75

    /// The gap between banner characters (`PROPB_GAP_WIDTH`, `cg_drawtools.c`).
    static let bannerGap: Int32 = 4

    /// The width of a banner space (`PROPB_SPACE_WIDTH`, `cg_drawtools.c`).
    static let bannerSpace: Int32 = 12

    /// The height of banner characters (`PROPB_HEIGHT`, `cg_drawtools.c`).
    static let bannerHeight: Int32 = 36

    /// For each ASCII character, its column, row and width in the proportional font's image, or a width of -1
    /// when it has none (`propMap`, `cg_drawtools.c`).
    static let proportionalMap: [(Int32, Int32, Int32)] = [
        (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1),
        (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1),
        (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1),
        (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, -1), (0, 0, 8), (11, 122, 7), (154, 181, 14),
        (55, 122, 17), (79, 122, 18), (101, 122, 23), (153, 122, 18), (9, 93, 7), (207, 122, 8), (230, 122, 9),
        (177, 122, 18), (30, 152, 18), (85, 181, 7), (34, 93, 11), (110, 181, 6), (130, 152, 14), (22, 64, 17),
        (41, 64, 12), (58, 64, 17), (78, 64, 18), (98, 64, 19), (120, 64, 18), (141, 64, 18), (204, 64, 16),
        (162, 64, 17), (182, 64, 18), (59, 181, 7), (35, 181, 7), (203, 152, 14), (56, 93, 14), (228, 152, 14),
        (177, 181, 18), (28, 122, 22), (5, 4, 18), (27, 4, 18), (48, 4, 18), (69, 4, 17), (90, 4, 13), (106, 4, 13),
        (121, 4, 18), (143, 4, 17), (164, 4, 8), (175, 4, 16), (195, 4, 18), (216, 4, 12), (230, 4, 23), (6, 34, 18),
        (27, 34, 18), (48, 34, 18), (68, 34, 18), (90, 34, 17), (110, 34, 18), (130, 34, 14), (146, 34, 18),
        (166, 34, 19), (185, 34, 29), (215, 34, 18), (234, 34, 18), (5, 64, 14), (60, 152, 7), (106, 151, 13),
        (83, 152, 7), (128, 122, 17), (4, 152, 21), (134, 181, 5), (5, 4, 18), (27, 4, 18), (48, 4, 18), (69, 4, 17),
        (90, 4, 13), (106, 4, 13), (121, 4, 18), (143, 4, 17), (164, 4, 8), (175, 4, 16), (195, 4, 18), (216, 4, 12),
        (230, 4, 23), (6, 34, 18), (27, 34, 18), (48, 34, 18), (68, 34, 18), (90, 34, 17), (110, 34, 18),
        (130, 34, 14), (146, 34, 18), (166, 34, 19), (185, 34, 29), (215, 34, 18), (234, 34, 18), (5, 64, 14),
        (153, 152, 13), (11, 181, 5), (180, 152, 13), (79, 93, 17), (0, 0, -1),
    ]

    /// For each capital letter, its column, row and width in the banner font's image (`propMapB`).
    static let bannerMap: [(Int32, Int32, Int32)] = [
        (11, 12, 33), (49, 12, 31), (85, 12, 31), (120, 12, 30), (156, 12, 21), (183, 12, 21), (207, 12, 32),
        (13, 55, 30), (49, 55, 13), (66, 55, 29), (101, 55, 31), (135, 55, 21), (158, 55, 40), (204, 55, 32),
        (12, 97, 31), (48, 97, 31), (82, 97, 30), (118, 97, 30), (153, 97, 30), (185, 97, 25), (213, 97, 30),
        (11, 139, 32), (42, 139, 51), (93, 139, 32), (126, 139, 31), (158, 139, 25),
    ]
}
