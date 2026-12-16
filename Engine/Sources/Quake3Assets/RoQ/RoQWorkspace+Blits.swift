// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`decodeCodeBook`, `blitVQQuad32fs`,
// `blit8_32`, `blit4_32`, `blit2_32`, `move8_32`, `move4_32`).
extension RoQWorkspace {
    /// Reads a codebook chunk into the 2×2, 4×4 and 8×8 cells, for four bytes to a pixel (`decodeCodeBook`).
    ///
    /// The argument's high byte is the number of 2×2 cells (0 for 256) and its low byte that of 4×4 cells; an
    /// argument of 0 means 256 of each. A 2×2 cell is four luma bytes and two chroma bytes; a 4×4 cell is four
    /// 2×2 cells' numbers, read two at a time, top half then bottom. Each 4×4 cell is also kept doubled in both
    /// directions as an 8×8 cell. id's paths for two bytes or one byte to a pixel, and for half or doubled height,
    /// never run in `cl_cin.c`, and aren't here.
    ///
    /// - Parameters:
    ///   - start: The offset of the chunk's data in ``file``.
    ///   - flags: The chunk's argument.
    mutating func decodeCodebook(at start: Int, flags: UInt16) {
        var twoCount = 256
        var fourCount = 256
        if flags != 0 {
            twoCount = Int(flags >> 8) == 0 ? 256 : Int(flags >> 8)
            fourCount = Int(flags & 0xFF)
        }
        var input = start
        for cell in 0..<twoCount {
            let first = byte(input + 4)
            let second = byte(input + 5)
            for sample in 0..<4 {
                cells2[cell * 4 + sample] = RoQColour.pixel(luma: byte(input + sample), first: first, second: second)
            }
            input += 6
        }
        var four = 0
        var eight = 0
        for _ in 0..<fourCount * 2 {
            var left = Int(byte(input)) * 4
            var right = Int(byte(input + 1)) * 4
            input += 2
            for _ in 0..<2 {
                // VQ2TO4: a row of the 4×4 cell, and two rows of the 8×8 one.
                let row = [cells2[left], cells2[left + 1], cells2[right], cells2[right + 1]]
                for pixel in row {
                    cells4[four] = pixel
                    four += 1
                }
                for _ in 0..<2 {
                    for pixel in row {
                        cells8[eight] = pixel
                        cells8[eight + 1] = pixel
                        eight += 2
                    }
                }
                left += 2
                right += 2
            }
        }
    }

    /// Returns the cell place at `index` of a frame's list, or `nil` past the list (`status[index]`).
    ///
    /// - Parameters:
    ///   - index: The place's number.
    ///   - isSecond: Whether the list is the second frame's.
    /// - Returns: The cell's word offset in ``pixels``.
    func cell(_ index: Int, second isSecond: Bool) -> Int? {
        guard index >= 0, index < Self.cellCapacity else { return nil }
        let place = isSecond ? secondCells[index] : firstCells[index]
        return place < 0 ? nil : Int(place)
    }

    /// Draws a frame's codes into one of the frames (`blitVQQuad32fs`).
    ///
    /// The codes are two bits each, read from 16-bit words high bits first. For each 8×8 cell: 0 leaves it, 1
    /// moves a block of the other frame by a motion code, 2 draws an 8×8 cell of the codebook, and 3 splits it into
    /// four 4×4 cells, each of which is left, moved, drawn from a 4×4 cell, or drawn as four 2×2 cells. It stops at
    /// the first place after the last cell, as id's loop does; id draws the first place even when there is none,
    /// which here draws nothing.
    ///
    /// - Parameters:
    ///   - start: The offset of the chunk's data in ``file``.
    ///   - isSecond: Whether the frame drawn is the second.
    ///   - lineBytes: The bytes of a row of the frame (`samplesPerLine`).
    mutating func drawCodes(at start: Int, second isSecond: Bool, lineBytes: Int) {
        // id steps rows as doubles: a row's length rounded down to eight bytes.
        let rowWords = (lineBytes >> 3) * 2
        var data = start
        var remaining = 0
        var codes: UInt16 = 0
        var index = 0
        func nextCode() -> UInt16 {
            if remaining == 0 {
                remaining = 7
                codes = UInt16(short(data))
                data += 2
            } else {
                remaining -= 1
            }
            let code = codes & 0xC000
            codes <<= 2
            return code
        }
        repeat {
            let destination = cell(index, second: isSecond)
            switch nextCode() {
            case 0x8000:
                copy(from: Int(byte(data)) * 64, in: \.cells8, to: destination, words: 8, rows: 8, rowWords: rowWords)
                data += 1
                index += 5
            case 0xC000:
                index += 1
                for _ in 0..<4 {
                    let place = cell(index, second: isSecond)
                    switch nextCode() {
                    case 0x8000:
                        copy(from: Int(byte(data)) * 16, in: \.cells4, to: place, words: 4, rows: 4, rowWords: rowWords)
                        data += 1
                    case 0xC000:
                        let offsets = [0, 2, lineBytes / 2, lineBytes / 2 + 2]
                        for offset in offsets {
                            let target = place.map { $0 + offset }
                            copy(
                                from: Int(byte(data)) * 4, in: \.cells2, to: target, words: 2, rows: 2,
                                rowWords: rowWords)
                            data += 1
                        }
                    case 0x4000:
                        move(place, by: motion[Int(byte(data))], words: 4, rowWords: rowWords)
                        data += 1
                    default: break
                    }
                    index += 1
                }
            case 0x4000:
                move(destination, by: motion[Int(byte(data))], words: 8, rowWords: rowWords)
                data += 1
                index += 5
            default:
                index += 5
            }
        } while cell(index, second: isSecond) != nil
    }

    /// Copies a codebook cell into a frame, row by row (`blit8_32`, `blit4_32`, `blit2_32`).
    ///
    /// - Parameters:
    ///   - source: The cell's first word in its codebook.
    ///   - codebook: The codebook.
    ///   - destination: The word offset in ``pixels`` of the cell's top left, or `nil` for none.
    ///   - words: The words of a row.
    ///   - rows: The number of rows.
    ///   - rowWords: The words from one row of the frame to the next.
    private mutating func copy(
        from source: Int, in codebook: KeyPath<RoQWorkspace, [UInt32]>, to destination: Int?, words: Int, rows: Int,
        rowWords: Int
    ) {
        guard let destination else { return }
        for row in 0..<rows {
            for word in 0..<words {
                store(self[keyPath: codebook][source + row * words + word], at: destination + row * rowWords + word)
            }
        }
    }

    /// Moves a block of the other frame onto a cell, row by row and eight bytes at a time (`move8_32`, `move4_32`).
    ///
    /// - Parameters:
    ///   - destination: The word offset of the cell's top left, or `nil` for none.
    ///   - offset: The byte offset from the cell to the block, from ``motion``.
    ///   - words: The words of a row, which is also the number of rows.
    ///   - rowWords: The words from one row to the next.
    private mutating func move(_ destination: Int?, by offset: Int32, words: Int, rowWords: Int) {
        guard let destination else { return }
        // A motion offset is a multiple of four bytes; id adds it to the cell's address as a signed 32-bit number.
        let source = destination + Int(offset) / 4
        for row in 0..<words {
            for pair in stride(from: 0, to: words, by: 2) {
                let from = source + row * rowWords + pair
                let low = pixel(from)
                let high = pixel(from + 1)
                let to = destination + row * rowWords + pair
                store(low, at: to)
                store(high, at: to + 1)
            }
        }
    }

    /// Writes a pixel of the frames, unless it is outside them.
    ///
    /// - Parameters:
    ///   - value: The pixel.
    ///   - index: Its word offset in ``pixels``.
    private mutating func store(_ value: UInt32, at index: Int) {
        if index >= 0, index < pixels.count { pixels[index] = value }
    }
}
