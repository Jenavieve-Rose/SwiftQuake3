// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A reader of one file in a ZIP archive, from its start to its end (`unzReadCurrentFile`, `unzip.c`).
///
/// ``ZipArchive`` uses one to read a whole file, and an open file handle keeps one between reads. It never
/// returns more than the size the directory states, and the read that reaches the end also checks the CRC-32.
///
/// ```swift
/// var reader = try ZipEntryReader(of: entry, in: file)
/// while !reader.isAtEnd { play(try reader.read(upTo: 4096)) }
/// ```
struct ZipEntryReader {
    /// The number that begins a file's own header.
    private static let headerSignature: UInt32 = 0x0403_4B50

    /// The size in bytes of a file's own header without its name and extra field.
    private static let headerSize = 30

    /// The flag of a header that leaves the checksum and sizes to a record after the data.
    private static let sizesFollowFlag: UInt16 = 8

    /// The most bytes taken from the archive at a time.
    private static let pieceSize = 1 << 18

    /// The file being read.
    let entry: ZipEntry

    /// The number of bytes of contents read so far.
    private(set) var position = 0

    /// The archive's file.
    private let file: RandomAccessFile

    /// The distance in bytes from the start of the archive's file to the stored data.
    private let dataOffset: Int

    /// The decompressor, or `nil` when the contents are stored unchanged.
    private let deflate: DeflateStream?

    /// The checksum of the contents read so far.
    private var checksum = CRC32()

    /// Creates a reader at the start of a file's contents.
    ///
    /// - Parameters:
    ///   - entry: The file's entry in the directory.
    ///   - file: The archive's file.
    /// - Throws: `MalformedDataError` when the file's own header disagrees with the directory, or the contents
    ///   are stored in an unsupported way.
    init(of entry: ZipEntry, in file: RandomAccessFile) throws(MalformedDataError) {
        self.entry = entry
        self.file = file
        dataOffset = try Self.dataOffset(of: entry, in: file)
        switch entry.method {
        case .stored: deflate = nil
        case .deflated:
            deflate = try DeflateStream(in: file, at: dataOffset, count: entry.compressedSize, for: entry.name)
        case .unsupported(let code):
            throw MalformedDataError(
                file: file.name, section: entry.name, offset: entry.headerOffset,
                reason: "compression method \(code) is not supported")
        }
    }

    /// A Boolean value that indicates whether all the contents have been read.
    var isAtEnd: Bool { position == entry.size }

    /// Reads the next bytes of the contents.
    ///
    /// - Parameter count: The most bytes to read. Zero or less reads nothing.
    /// - Returns: `count` bytes, or fewer when the contents end first.
    /// - Throws: `MalformedDataError` when the data is damaged or is not as long as the directory states.
    mutating func read(upTo count: Int) throws(MalformedDataError) -> [UInt8] {
        let wanted = min(max(0, count), entry.size - position)
        guard wanted > 0 else { return [] }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(wanted)
        while bytes.count < wanted {
            let pieceSize = min(wanted - bytes.count, Self.pieceSize)
            let piece: Data
            if let deflate {
                piece = try deflate.read(upTo: pieceSize)
            } else {
                let offset = dataOffset + position + bytes.count
                piece = try file.read(at: offset, count: pieceSize, for: entry.name)
            }
            if piece.isEmpty { throw malformed("ends after \(position + bytes.count) of its \(entry.size) bytes") }
            bytes.append(contentsOf: piece)
        }
        checksum.update(with: bytes)
        position += wanted
        if isAtEnd { try checkEnd() }
        return bytes
    }

    /// Checks that the contents are complete and undamaged.
    ///
    /// - Throws: `MalformedDataError` when the CRC-32 is wrong or the stream goes on.
    private func checkEnd() throws(MalformedDataError) {
        if let deflate, try !deflate.read(upTo: 1).isEmpty { throw malformed("goes on after its \(entry.size) bytes") }
        guard checksum.value == entry.checksum else { throw malformed("the CRC-32 is wrong") }
    }

    /// Returns an error about the file's data.
    ///
    /// - Parameter reason: What is wrong, in a few words.
    /// - Returns: The error, with the place of the data in the archive.
    private func malformed(_ reason: String) -> MalformedDataError {
        MalformedDataError(file: file.name, section: entry.name, offset: dataOffset, reason: reason)
    }

    /// Returns the place of a file's data, after checking its own header against the directory
    /// (`unzlocal_CheckCurrentFileCoherencyHeader`, `unzip.c`).
    ///
    /// - Parameters:
    ///   - entry: The file's entry in the directory.
    ///   - file: The archive's file.
    /// - Returns: The distance in bytes from the start of the archive's file to the data.
    /// - Throws: `MalformedDataError` when the header is cut short or disagrees with the directory.
    private static func dataOffset(
        of entry: ZipEntry, in file: RandomAccessFile
    ) throws(MalformedDataError) -> Int {
        let header = [UInt8](try file.read(at: entry.headerOffset, count: headerSize, for: entry.name))
        var reader = BinaryReader(header, file: file.name, section: entry.name, startingAt: entry.headerOffset)
        guard try reader.read(UInt32.self) == headerSignature else { throw reader.malformed("has no header") }
        try reader.skip(2)
        let flags = try reader.read(UInt16.self)
        let method = ZipEntry.Method(code: try reader.read(UInt16.self))
        try reader.skip(4)
        let checksum = try reader.read(UInt32.self)
        let compressedSize = try reader.read(UInt32.self)
        let size = try reader.read(UInt32.self)
        let haveSizes = flags & sizesFollowFlag == 0
        let agree =
            checksum == entry.checksum && Int(compressedSize) == entry.compressedSize && Int(size) == entry.size
        guard method == entry.method, agree || !haveSizes else {
            throw reader.malformed("the header and the directory disagree")
        }
        let nameSize = Int(try reader.read(UInt16.self))
        let offset = entry.headerOffset + headerSize + nameSize + Int(try reader.read(UInt16.self))
        guard offset + entry.compressedSize <= file.size else { throw reader.malformed("the data is cut short") }
        return offset
    }
}
