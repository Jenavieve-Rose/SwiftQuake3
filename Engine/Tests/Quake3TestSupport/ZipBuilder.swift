// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
import Quake3FileSystem
import Quake3Foundation

/// A ZIP archive that a test puts together in memory, whole or damaged on purpose.
///
/// Add files, then write ``data`` to disk as a PK3. Every number an archive states about a file is a property
/// of its ``Entry``, so a test can make it lie.
///
/// ```swift
/// var builder = ZipBuilder()
/// builder.add("default.cfg", "unbindall\n")
/// try builder.data.write(to: folder.appending(path: "pak0.pk3"))
/// ```
public struct ZipBuilder: Sendable {
    /// A file in the archive, with what the archive states about it.
    public struct Entry: Sendable {
        /// The path in the archive.
        public var name: String

        /// The number of the compression method: 0 for stored, 8 for deflated.
        public var method: UInt16

        /// The flags, of which bit 0 marks an encrypted file.
        public var flags: UInt16 = 0

        /// The stated CRC-32.
        public var checksum: UInt32

        /// The stated size of the contents in bytes.
        public var size: UInt32

        /// The stated size of the stored data in bytes.
        public var compressedSize: UInt32

        /// The stored data.
        public var storedData: Data
    }

    /// The files, in the order of the directory.
    public var entries: [Entry] = []

    /// The bytes in front of the archive, which its offsets leave out.
    public var prefix = Data()

    /// The number of files the end record states, or `nil` for the true one.
    public var statedCount: UInt16?

    /// Creates an archive without files.
    public init() {}

    /// Adds a file.
    ///
    /// ```swift
    /// builder.add("maps/q3dm1.bsp", bytes, isDeflated: false)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The path in the archive.
    ///   - contents: The contents.
    ///   - isDeflated: A Boolean value that indicates whether the contents are compressed.
    public mutating func add(_ name: String, _ contents: [UInt8], isDeflated: Bool = true) {
        var checksum = CRC32()
        checksum.update(with: contents)
        let deflated = isDeflated ? try? (Data(contents) as NSData).compressed(using: .zlib) as Data : nil
        let stored = deflated ?? Data(contents)
        entries.append(
            Entry(
                name: name, method: deflated == nil ? 0 : 8, checksum: checksum.value, size: UInt32(contents.count),
                compressedSize: UInt32(stored.count), storedData: stored))
    }

    /// Adds a file that holds text.
    ///
    /// - Parameters:
    ///   - name: The path in the archive.
    ///   - text: The contents, one byte for each scalar.
    public mutating func add(_ name: String, _ text: String) { add(name, text.gameBytes) }

    /// The archive's bytes.
    ///
    /// - Complexity: O(*n*), where *n* is the size of the archive.
    public var data: Data {
        var archive = ByteBuilder()
        var directory = ByteBuilder()
        for entry in entries {
            let offset = UInt32(archive.count)
            archive.append(UInt32(0x0403_4B50))
            Self.appendFields(of: entry, to: &archive)
            archive.append(bytes: entry.name.gameBytes)
            archive.append(bytes: entry.storedData)

            directory.append(UInt32(0x0201_4B50))
            directory.append(UInt16(20))
            Self.appendFields(of: entry, to: &directory)
            directory.append(bytes: [UInt8](repeating: 0, count: 10))
            directory.append(offset)
            directory.append(bytes: entry.name.gameBytes)
        }
        let directoryOffset = UInt32(archive.count)
        let count = statedCount ?? UInt16(entries.count)
        archive.append(bytes: directory.data)
        archive.append(UInt32(0x0605_4B50))
        archive.append(UInt32(0))
        archive.append(count)
        archive.append(count)
        archive.append(UInt32(directory.count))
        archive.append(directoryOffset)
        archive.append(UInt16(0))
        return prefix + archive.data
    }

    /// Appends the fields that a file's own header and its directory entry share.
    ///
    /// - Parameters:
    ///   - entry: The file.
    ///   - builder: The bytes to append to.
    private static func appendFields(of entry: Entry, to builder: inout ByteBuilder) {
        builder.append(UInt16(20))
        builder.append(entry.flags)
        builder.append(entry.method)
        builder.append(UInt32(0))
        builder.append(entry.checksum)
        builder.append(entry.compressedSize)
        builder.append(entry.size)
        builder.append(UInt16(entry.name.gameBytes.count))
        builder.append(UInt16(0))
    }
}
