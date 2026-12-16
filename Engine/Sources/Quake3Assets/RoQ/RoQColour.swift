// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`ROQ_GenYUVTables`, `yuv_to_rgb24`).

/// id's conversion of a film's YCbCr samples to the pixels it draws (`ROQ_GenYUVTables` and `yuv_to_rgb24`).
///
/// The five tables are made once, in single precision and truncated as id's are, so that every pixel is the byte
/// id's code makes. Only the 32-bit conversion is here: `cl_cin.c` always decodes four bytes to a pixel
/// (`initRoQ`), so its 16-bit `yuv_to_rgb` never runs.
///
/// ```swift
/// let pixel = RoQColour.pixel(luma: 235, first: 128, second: 128)  // 0xFFEBEBEB: nearly white
/// ```
enum RoQColour {
    /// The luma term of each byte: the byte times 64, with its top six bits below (`ROQ_YY_tab`).
    static let lumaTable: [Int] = (0..<256).map { ($0 << 6) | ($0 >> 2) }

    /// The blue term of each value of the conversion's first chroma byte (`ROQ_UB_tab`).
    static let blueTable: [Int] = table(scale: (1.772 as Float) / 2 * 64 + 0.5, rounding: 32)

    /// The red term of each value of the second chroma byte (`ROQ_VR_tab`).
    static let redTable: [Int] = table(scale: (1.402 as Float) / 2 * 64 + 0.5, rounding: 32)

    /// The green term of each value of the first chroma byte, without rounding (`ROQ_UG_tab`).
    static let firstGreenTable: [Int] = table(scale: -((0.344_14 as Float) / 2 * 64 + 0.5), rounding: 0)

    /// The green term of each value of the second chroma byte (`ROQ_VG_tab`).
    static let secondGreenTable: [Int] = table(scale: -((0.714_14 as Float) / 2 * 64 + 0.5), rounding: 32)

    /// Returns one of the chroma tables: each byte centred on zero and doubled, times `scale`, plus `rounding`,
    /// truncated toward zero.
    ///
    /// - Parameters:
    ///   - scale: The factor, in 64ths, already rounded by id's added half.
    ///   - rounding: What is added before truncating: 32 for half a step of the final shift, or 0.
    /// - Returns: The 256 terms.
    private static func table(scale: Float, rounding: Float) -> [Int] {
        (0..<256).map { index in
            let centred = Float(2 * index - 255)
            return Int(scale * centred + rounding)
        }
    }

    /// Returns the pixel of one luma sample and its cell's two chroma bytes (`yuv_to_rgb24`).
    ///
    /// The arguments are in the order id passes them: the chunk's fifth byte of a cell is `first` and its sixth
    /// `second`. Each channel is the sum of its terms shifted down by six and clamped to 0…255.
    ///
    /// ```swift
    /// let pixel = RoQColour.pixel(luma: 0, first: 128, second: 128)  // 0xFF000000: black
    /// ```
    ///
    /// - Parameters:
    ///   - luma: The luma byte.
    ///   - first: The chroma byte id passes second (`u`).
    ///   - second: The chroma byte id passes third (`v`).
    /// - Returns: The pixel as a little-endian word: red in the low byte, then green, blue and an alpha of 255.
    static func pixel(luma: UInt8, first: UInt8, second: UInt8) -> UInt32 {
        let base = lumaTable[Int(luma)]
        let red = clamp((base + redTable[Int(second)]) >> 6)
        let green = clamp((base + firstGreenTable[Int(first)] + secondGreenTable[Int(second)]) >> 6)
        let blue = clamp((base + blueTable[Int(first)]) >> 6)
        return red | green << 8 | blue << 16 | 0xFF00_0000
    }

    /// Returns a channel clamped to a byte.
    ///
    /// - Parameter value: The channel before clamping.
    /// - Returns: The value limited to 0…255.
    private static func clamp(_ value: Int) -> UInt32 {
        UInt32(min(max(value, 0), 255))
    }
}
