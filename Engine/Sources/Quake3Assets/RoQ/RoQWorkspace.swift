// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`cinematics_t cin`, `vq2`, `vq4`, `vq8`).

/// The memory every film shares while it decodes (`cin` and the codebooks `vq2`, `vq4` and `vq8`, `cl_cin.c`).
///
/// id keeps one set of these for all sixteen films: the two frames being drawn, the chunk just read, the motion
/// table, the cells' places in the frames, and the codebook. Only one film decodes at a time; when another runs,
/// the client starts that one again from its first chunk (`CIN_RunCinematic`). The client keeps one workspace and
/// hands it to each ``RoQDecoder`` call. ``reset()`` clears it as id's `CIN_PlayCinematic` does, which leaves the
/// codebooks as they were: a film that draws before its first codebook draws the last film's cells, as in id's.
///
/// Reads and writes outside id's arrays, which only damaged films make, read zeros and are dropped
/// (`Reference/DIFFERENCES.md`).
///
/// ```swift
/// var workspace = RoQWorkspace()
/// var decoder = RoQDecoder()
/// if decoder.open(contents, in: &workspace) != nil { _ = decoder.interrupt(in: &workspace) }
/// ```
public struct RoQWorkspace: Sendable {
    /// The size of id's buffer for a chunk in bytes (`cin.file`).
    static let fileCapacity = 65_536

    /// The words of id's two frames: 512 × 512 pixels each (`cin.linbuf`).
    static let pixelCapacity = 512 * 512 * 2

    /// The number of cell places id keeps for each frame (`cin.qStatus`).
    static let cellCapacity = 32_768

    /// The frames' pixels as little-endian words, red in the low byte (`cin.linbuf`).
    ///
    /// The first frame starts at word 0 and the second at the film's `screenDelta`; frames alternate, each built
    /// from the other.
    var pixels: [UInt32]

    /// The chunk just read, then the next chunk's header (`cin.file`), and 8 bytes more.
    ///
    /// id's buffer is followed by its table of sound steps, so a read of a whole 65,536-byte chunk and its next header
    /// overwrites the first four steps. The last 8 bytes here are those steps; ``square(_:)`` reads them from here.
    var file: [UInt8]

    /// The byte offset from a cell to the block it is moved from, for each motion code (`cin.mcomp`).
    var motion: [Int32]

    /// The word offset of each cell of the first frame, in decoding order, or -1 at the end (`cin.qStatus[0]`).
    var firstCells: [Int32]

    /// The word offset of each cell of the second frame, or -1 at the end (`cin.qStatus[1]`).
    var secondCells: [Int32]

    /// The offsets and size the cell places were last laid out for, in pixels (`cin.oldXOff`, `oldYOff`,
    /// `oldxsize`, `oldysize`).
    var layout: (x: Int, y: Int, width: Int, height: Int) = (0, 0, 0, 0)

    /// The handle of the film that decoded last (`cin.currentHandle`).
    ///
    /// The client sets it when a film starts; a film whose handle isn't this one starts again from its first chunk
    /// before it decodes.
    public var currentHandle = 0

    /// The 2×2 cells of the codebook, four words each (`vq2`).
    var cells2 = [UInt32](repeating: 0, count: 8192)

    /// The 4×4 cells, sixteen words each (`vq4`).
    var cells4 = [UInt32](repeating: 0, count: 32_768)

    /// The 8×8 cells, each a 4×4 cell doubled in both directions, sixty-four words each (`vq8`).
    var cells8 = [UInt32](repeating: 0, count: 131_072)

    /// Creates a workspace of zeros, as id's statics start.
    public init() {
        pixels = [UInt32](repeating: 0, count: Self.pixelCapacity)
        file = [UInt8](repeating: 0, count: Self.fileCapacity + 8)
        motion = [Int32](repeating: 0, count: 256)
        firstCells = [Int32](repeating: -1, count: Self.cellCapacity)
        secondCells = [Int32](repeating: -1, count: Self.cellCapacity)
    }

    /// Clears everything but the codebooks, as id's `CIN_PlayCinematic` clears `cin`.
    ///
    /// ```swift
    /// workspace.reset()
    /// workspace.currentHandle = handle
    /// ```
    public mutating func reset() {
        let codebooks = (cells2, cells4, cells8)
        self = RoQWorkspace()
        (cells2, cells4, cells8) = codebooks
    }

    /// Returns a byte of ``file``, or zero past it.
    ///
    /// - Parameter index: The byte's offset.
    /// - Returns: The byte.
    func byte(_ index: Int) -> UInt8 {
        index >= 0 && index < file.count ? file[index] : 0
    }

    /// Returns the two little-endian bytes of ``file`` at `index` as a number.
    ///
    /// - Parameter index: The first byte's offset.
    /// - Returns: The number.
    func short(_ index: Int) -> Int {
        Int(byte(index)) | Int(byte(index + 1)) << 8
    }

    /// Returns the sound step of a byte (`cin.sqrTable`), whose first four entries share memory with the end of a
    /// whole chunk's read.
    ///
    /// - Parameter value: The byte.
    /// - Returns: The step.
    func square(_ value: UInt8) -> Int16 {
        guard value < 4 else { return RoQAudio.squares[Int(value)] }
        return Int16(bitPattern: UInt16(short(Self.fileCapacity + 2 * Int(value))))
    }

    /// Writes the first four sound steps into memory, as `RllSetupTable` does.
    mutating func setUpSquares() {
        for value in 0..<4 {
            let bits = UInt16(bitPattern: RoQAudio.squares[value])
            file[Self.fileCapacity + 2 * value] = UInt8(truncatingIfNeeded: bits)
            file[Self.fileCapacity + 2 * value + 1] = UInt8(truncatingIfNeeded: bits >> 8)
        }
    }

    /// Returns the word of a frame at `index`, or zero outside the frames.
    ///
    /// - Parameter index: The word's offset in ``pixels``.
    /// - Returns: The pixel.
    func pixel(_ index: Int) -> UInt32 {
        index >= 0 && index < pixels.count ? pixels[index] : 0
    }

    /// Returns `count` words of the frames from `start` as bytes, zeros outside them.
    ///
    /// - Parameters:
    ///   - start: The first word's offset in ``pixels``.
    ///   - count: The number of words.
    /// - Returns: Four bytes for each word: red, green, blue, alpha.
    public func pixelBytes(from start: Int, count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count * 4)
        for index in 0..<count {
            let word = pixel(start + index)
            bytes[index * 4] = UInt8(truncatingIfNeeded: word)
            bytes[index * 4 + 1] = UInt8(truncatingIfNeeded: word >> 8)
            bytes[index * 4 + 2] = UInt8(truncatingIfNeeded: word >> 16)
            bytes[index * 4 + 3] = UInt8(truncatingIfNeeded: word >> 24)
        }
        return bytes
    }

    /// Returns a byte of the frames, as id's `CIN_DrawCinematic` reads `linbuf` when it shrinks a frame.
    ///
    /// - Parameter offset: The byte's offset from the start of the frames.
    /// - Returns: The byte, or zero outside the frames.
    public func pixelByte(_ offset: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: pixel(offset >> 2) >> ((offset & 3) * 8))
    }
}
