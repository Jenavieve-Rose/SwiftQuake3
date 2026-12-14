// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
public import Quake3Foundation

/// A ZIP archive open for reading, the container behind every PK3 (`unzip.c`).
///
/// Opening one reads its directory into ``entries``; contents are read only when asked for. Damaged archives
/// are refused with the place of the damage, as are ZIP64 archives, encrypted ones and ones in several parts.
/// Copies share the open file, and any number of tasks may read at once.
///
/// ```swift
/// let archive = try ZipArchive(at: url, name: "baseq3/pak0.pk3")
/// if let entry = archive.entries.first(where: { $0.name == "default.cfg" }) {
///     let bytes = try archive.contents(of: entry)
/// }
/// ```
public struct ZipArchive: Sendable {
    /// The files in the archive, in the order of its directory.
    public let entries: [ZipEntry]

    /// The archive's file.
    let file: RandomAccessFile

    /// Opens an archive and reads its directory.
    ///
    /// - Parameters:
    ///   - url: The archive's location.
    ///   - name: The archive's name for error messages.
    /// - Throws: `MalformedDataError` when the file can't be opened or is not an archive that can be read.
    public init(at url: URL, name: String) throws(MalformedDataError) {
        file = try RandomAccessFile(at: url, name: name)
        entries = try ZipDirectory(of: file).entries(in: file)
    }

    /// The CRC-32 of each file that isn't empty, in order, as little-endian bytes.
    ///
    /// Both of the game's checksums are taken over it (`FS_LoadZipFile`, `files.c`).
    ///
    /// - Complexity: O(*n*), where *n* is the number of entries.
    private var identity: [UInt8] {
        var writer = ByteWriter()
        for entry in entries where entry.size > 0 { writer.write(entry.checksum) }
        return writer.bytes
    }

    /// The checksum that tells servers and clients which archive this is.
    ///
    /// - Complexity: O(*n*), where *n* is the number of entries.
    public var checksum: UInt32 { BlockChecksum.checksum(of: identity) }

    /// Returns the checksum that proves to a pure server that the client holds this archive.
    ///
    /// ```swift
    /// let proof = archive.pureChecksum(feed: serverFeed)
    /// ```
    ///
    /// - Parameter feed: The number the server picked for the running map.
    /// - Returns: The checksum, which is different for every feed.
    /// - Complexity: O(*n*), where *n* is the number of entries.
    public func pureChecksum(feed: Int32) -> UInt32 { BlockChecksum.checksum(of: identity, key: feed) }

    /// Reads the whole contents of a file in the archive.
    ///
    /// ```swift
    /// let script = String(gameBytes: try archive.contents(of: entry))
    /// ```
    ///
    /// - Parameter entry: One of ``entries``.
    /// - Returns: The contents, whose size and CRC-32 are those the archive states.
    /// - Throws: `MalformedDataError` when the data is damaged or stored in an unsupported way.
    public func contents(of entry: ZipEntry) throws(MalformedDataError) -> [UInt8] {
        var reader = try ZipEntryReader(of: entry, in: file)
        return try reader.read(upTo: entry.size)
    }
}
