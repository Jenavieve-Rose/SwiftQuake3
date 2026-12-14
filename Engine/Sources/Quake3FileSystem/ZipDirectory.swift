// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The place of a ZIP archive's directory, read from the record at the archive's end.
///
/// ``ZipArchive`` makes one when it opens, only to get the entries. Every count and size is checked against
/// the file before it is used.
///
/// ```swift
/// let entries = try ZipDirectory(of: file).entries(in: file)
/// ```
struct ZipDirectory {
    /// The size in bytes of the end record without its comment.
    private static let endRecordSize = 22

    /// The bytes that begin the end record.
    private static let endSignature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]

    /// The number that begins each directory entry.
    private static let entrySignature: UInt32 = 0x0201_4B50

    /// The smallest size in bytes of a directory entry.
    private static let minimumEntrySize = 46

    /// How far from the end of the file the end record is looked for (`unzlocal_SearchCentralDir`).
    private static let searchLength = 0xFFFF

    /// The most contents DEFLATE can put in one stored byte.
    private static let greatestRatio = 1032

    /// The number of entries.
    private let count: Int

    /// The directory's size in bytes.
    private let size: Int

    /// The distance in bytes from the start of the file to the directory.
    private let offset: Int

    /// The number of bytes in front of the archive itself, which its own offsets leave out.
    private let prefixSize: Int

    /// Finds and reads the end record.
    ///
    /// - Parameter file: The archive's file.
    /// - Throws: `MalformedDataError` when there is no end record, when it contradicts the file, or when the
    ///   archive is ZIP64 or has several parts.
    init(of file: RandomAccessFile) throws(MalformedDataError) {
        let section = "end record"
        let tailOffset = max(0, file.size - Self.searchLength)
        let tail = [UInt8](try file.read(at: tailOffset, count: file.size - tailOffset, for: section))
        guard let start = Self.endRecordIndex(in: tail) else {
            throw MalformedDataError(file: file.name, section: section, offset: file.size, reason: "not found")
        }
        let endOffset = tailOffset + start
        var reader = BinaryReader(Array(tail[start...]), file: file.name, section: section, startingAt: endOffset)
        try reader.skip(4)
        let disk = try reader.read(UInt16.self)
        let directoryDisk = try reader.read(UInt16.self)
        let countOnDisk = try reader.read(UInt16.self)
        let count = try reader.read(UInt16.self)
        let size = try reader.read(UInt32.self)
        let offset = try reader.read(UInt32.self)
        guard count != .max, size != .max, offset != .max else { throw reader.malformed("ZIP64 is not supported") }
        guard disk == 0, directoryDisk == 0, countOnDisk == count else {
            throw reader.malformed("archives in several parts are not supported")
        }
        guard count > 0 else { throw reader.malformed("the archive is empty") }
        guard Int(offset) + Int(size) <= endOffset else {
            throw reader.malformed("the directory, \(size) bytes at \(offset), runs into the end record")
        }
        guard Int(count) * Self.minimumEntrySize <= Int(size) else {
            throw reader.malformed("\(count) entries can't fit in a directory of \(size) bytes")
        }
        self.count = Int(count)
        self.size = Int(size)
        prefixSize = endOffset - Int(size) - Int(offset)
        self.offset = prefixSize + Int(offset)
    }

    /// Returns the position of the last end record.
    ///
    /// - Parameter bytes: The end of the file.
    /// - Returns: The index of the record's first byte, or `nil` when there is no whole record.
    private static func endRecordIndex(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= endRecordSize else { return nil }
        return (0...(bytes.count - endRecordSize)).last { index in
            bytes[index] == endSignature[0] && bytes[index..<(index + 4)].elementsEqual(endSignature)
        }
    }

    /// Reads the entries.
    ///
    /// - Parameter file: The archive's file.
    /// - Returns: The entries in the directory's order.
    /// - Throws: `MalformedDataError` when the directory is cut short, an entry contradicts the file, or an
    ///   entry is encrypted.
    func entries(in file: RandomAccessFile) throws(MalformedDataError) -> [ZipEntry] {
        let bytes = [UInt8](try file.read(at: offset, count: size, for: "directory"))
        var reader = BinaryReader(bytes, file: file.name, section: "directory", startingAt: offset)
        var entries: [ZipEntry] = []
        entries.reserveCapacity(count)
        for _ in 0..<count { entries.append(try readEntry(from: &reader)) }
        return entries
    }

    /// Reads one entry.
    ///
    /// - Parameter reader: The directory's reader, at the entry's start. It moves to the next one.
    /// - Returns: The entry.
    /// - Throws: `MalformedDataError` when the entry is cut short, contradicts the file or is encrypted.
    private func readEntry(from reader: inout BinaryReader) throws(MalformedDataError) -> ZipEntry {
        guard try reader.read(UInt32.self) == Self.entrySignature else {
            throw reader.malformed("an entry has the wrong signature")
        }
        try reader.skip(4)
        let flags = try reader.read(UInt16.self)
        let method = ZipEntry.Method(code: try reader.read(UInt16.self))
        try reader.skip(4)
        let checksum = try reader.read(UInt32.self)
        let compressedSize = try reader.read(UInt32.self)
        let size = try reader.read(UInt32.self)
        let nameSize = Int(try reader.read(UInt16.self))
        let extraSize = Int(try reader.read(UInt16.self))
        let commentSize = Int(try reader.read(UInt16.self))
        try reader.skip(8)
        let headerOffset = try reader.read(UInt32.self)
        let name = try reader.readText(width: nameSize)
        try reader.skip(extraSize + commentSize)

        guard flags & 1 == 0 else { throw reader.malformed("\(name) is encrypted") }
        guard compressedSize != .max, size != .max, headerOffset != .max else {
            throw reader.malformed("\(name) is a ZIP64 entry, which is not supported")
        }
        guard Int(headerOffset) + Int(compressedSize) <= offset - prefixSize else {
            throw reader.malformed("the data of \(name) runs into the directory")
        }
        guard Self.isPossible(size: Int(size), compressedSize: Int(compressedSize), method: method) else {
            throw reader.malformed("\(name) can't hold \(size) bytes in \(compressedSize)")
        }
        return ZipEntry(
            name: name, method: method, checksum: checksum, compressedSize: Int(compressedSize), size: Int(size),
            headerOffset: prefixSize + Int(headerOffset))
    }

    /// Returns `true` if a file's two sizes agree with how it is stored; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - size: The size of the contents in bytes.
    ///   - compressedSize: The size of the stored data in bytes.
    ///   - method: How the contents are stored.
    /// - Returns: `true` if such a file can exist, or can't be judged because the method is unsupported;
    ///   otherwise, `false`.
    private static func isPossible(size: Int, compressedSize: Int, method: ZipEntry.Method) -> Bool {
        switch method {
        case .stored: size == compressedSize
        case .deflated: size <= compressedSize * greatestRatio
        case .unsupported: true
        }
    }
}
