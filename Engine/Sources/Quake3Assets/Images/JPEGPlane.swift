// SPDX-License-Identifier: GPL-2.0-or-later

/// The samples of one component of a JPEG image.
///
/// ``JPEGImage`` fills one for each component block by block. ``enlarged(across:down:toWidth:height:)`` then brings
/// a component that was stored smaller up to the size of the picture.
struct JPEGPlane {
    /// The number of samples in a row that belong to the picture.
    ///
    /// The rest fill up the last block.
    let usedWidth: Int

    /// The number of rows that belong to the picture.
    let usedHeight: Int

    /// The distance from one row to the next in ``samples``.
    let rowSize: Int

    /// The samples in rows.
    var samples: [UInt8]

    /// Returns the samples at the picture's size (`jdsample.c`).
    ///
    /// A component of half the width, or half the width and height, is blended between neighbours as id's
    /// `h2v1_fancy_upsample` and `h2v2_fancy_upsample` do. In any other case samples are repeated.
    ///
    /// - Parameters:
    ///   - across: How many pixels of the picture one sample stands for across.
    ///   - down: How many it stands for down.
    ///   - width: The picture's width.
    ///   - height: The picture's height.
    /// - Returns: One sample for each pixel, in rows of `width`.
    func enlarged(across: Int, down: Int, toWidth width: Int, height: Int) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity((width + 1) * height)
        for row in 0..<height {
            if across == 2, down <= 2, usedWidth > 2 {
                if down == 1 { appendBlended(row: row, to: &result) }
                if down == 2 { appendBlended(row: row / 2, with: row % 2 == 0 ? -1 : 1, to: &result) }
            } else {
                let start = row / down * rowSize
                for column in 0..<width { result.append(samples[start + column / across]) }
            }
            // An odd width leaves half of the last sample over.
            result.removeLast(result.count - (row + 1) * width)
        }
        return result
    }

    /// Appends a row at twice the width, three quarters of each pixel from the nearer sample.
    ///
    /// - Parameters:
    ///   - row: The row of samples.
    ///   - result: The picture's samples so far.
    private func appendBlended(row: Int, to result: inout [UInt8]) {
        let start = row * rowSize
        let last = usedWidth - 1
        for column in 0...last {
            let sample = Int32(samples[start + column])
            let before = Int32(samples[start + max(column - 1, 0)])
            let after = Int32(samples[start + min(column + 1, last)])
            result.append(UInt8(truncatingIfNeeded: (sample * 3 + before + 1) >> 2))
            result.append(UInt8(truncatingIfNeeded: (sample * 3 + after + 2) >> 2))
        }
    }

    /// Appends a row at twice the width, blended with the row above or below it as well.
    ///
    /// - Parameters:
    ///   - row: The nearer row of samples.
    ///   - step: −1 to blend with the row above, 1 for the one below. At the picture's edge the row stands in
    ///     for the one that is missing.
    ///   - result: The picture's samples so far.
    private func appendBlended(row: Int, with step: Int, to result: inout [UInt8]) {
        let near = row * rowSize
        let far = min(max(row + step, 0), usedHeight - 1) * rowSize
        let last = usedWidth - 1
        var before = Int32(samples[near]) * 3 + Int32(samples[far])
        var current = before
        for column in 0...last {
            let next = min(column + 1, last)
            let after = Int32(samples[near + next]) * 3 + Int32(samples[far + next])
            result.append(UInt8(truncatingIfNeeded: (current * 3 + before + 8) >> 4))
            result.append(UInt8(truncatingIfNeeded: (current * 3 + after + 7) >> 4))
            before = current
            current = after
        }
    }
}
