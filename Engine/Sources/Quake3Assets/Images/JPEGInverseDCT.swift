// SPDX-License-Identifier: GPL-2.0-or-later

/// The transform that turns a JPEG block's frequencies into samples (`jpeg_idct_float`, `jidctflt.c`).
///
/// id's configuration of `jpeg-6` selects the floating-point transform, and this one does the same sums in the
/// same order, so its samples are the same to the last bit. Eight columns are worked on at once. It has no cases
/// because it is never instantiated.
///
/// ```swift
/// let factors = JPEGInverseDCT.factors(for: quantizationTable)
/// JPEGInverseDCT.transform(block, into: &plane, at: start, rowSize: rowSize)
/// ```
enum JPEGInverseDCT {
    /// A block of 64 values, as 8 rows of 8.
    typealias Block = InlineArray<8, SIMD8<Float>>

    /// What the transform leaves out of its sums for each row and column (`aanscalefactor`, `jddctmgr.c`).
    private static let scales = [
        1.0, 1.387039845, 1.306562965, 1.175875602, 1.0, 0.785694958, 0.541196100, 0.275899379,
    ]

    /// Returns what to multiply each stored frequency by.
    ///
    /// - Parameter table: The file's quantization table, in the order of a block's rows.
    /// - Returns: The table with the transform's own scales included.
    static func factors(for table: [Int32]) -> [Float] {
        table.enumerated().map { index, value in Float(Double(value) * scales[index / 8] * scales[index % 8]) }
    }

    /// Transforms a block and stores its samples.
    ///
    /// - Parameters:
    ///   - block: The frequencies, already multiplied by the ``factors(for:)`` of their table.
    ///   - plane: The component's samples.
    ///   - start: The position in `plane` of the block's first sample.
    ///   - rowSize: The distance in `plane` from one row to the next.
    static func transform(_ block: Block, into plane: inout [UInt8], at start: Int, rowSize: Int) {
        let columns = combine(block)
        var turned = Block(repeating: .zero)
        for row in 0..<8 {
            for column in 0..<8 { turned[column][row] = columns[row][column] }
        }
        let results = combine(turned)
        for column in 0..<8 {
            let values = results[column]
            for row in 0..<8 { plane[start + row * rowSize + column] = sample(values[row]) }
        }
    }

    /// Returns a sample from a transformed value (`range_limit`, `prepare_range_limit_table`, `jdmaster.c`).
    ///
    /// Values are eight times too large and round zero, and samples round 128. id's table is looked up with the
    /// lowest ten bits only, which shows with damaged files.
    ///
    /// - Parameter value: The value.
    /// - Returns: The sample, limited to 0 to 255.
    private static func sample(_ value: Float) -> UInt8 {
        let rounded = (Int(value) + 4) >> 3
        let wrapped = (rounded & 1023) ^ 512
        return UInt8(truncatingIfNeeded: max(0, min(255, wrapped - 512 + 128)))
    }

    /// Transforms the eight columns of a block.
    ///
    /// - Parameter f: The rows, from the average to the highest frequency.
    /// - Returns: The rows of results.
    private static func combine(_ f: Block) -> Block {
        // The even part.
        let sum04 = f[0] + f[4]
        let difference04 = f[0] - f[4]
        let sum26 = f[2] + f[6]
        let turned26 = (f[2] - f[6]) * 1.414213562 - sum26
        let even0 = sum04 + sum26
        let even3 = sum04 - sum26
        let even1 = difference04 + turned26
        let even2 = difference04 - turned26

        // The odd part.
        let sum53 = f[5] + f[3]
        let difference53 = f[5] - f[3]
        let sum17 = f[1] + f[7]
        let difference17 = f[1] - f[7]
        let odd7 = sum17 + sum53
        let shared = (difference53 + difference17) * 1.847759065
        let low = 1.082392200 * difference17 - shared
        let high = -2.613125930 * difference53 + shared
        let odd6 = high - odd7
        let odd5 = (sum17 - sum53) * 1.414213562 - odd6
        let odd4 = low + odd5
        return [
            even0 + odd7, even1 + odd6, even2 + odd5, even3 - odd4, even3 + odd4, even2 - odd5, even1 - odd6,
            even0 - odd7,
        ]
    }
}
