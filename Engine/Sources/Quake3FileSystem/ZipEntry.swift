// SPDX-License-Identifier: GPL-2.0-or-later

/// A file in a ZIP archive, as the archive's directory describes it.
///
/// ``ZipArchive`` reads one for each file when it opens, and takes one back to say which file to read.
/// Folders appear as entries of no size whose name ends in a slash.
///
/// ```swift
/// for entry in archive.entries where entry.size > 0 { print(entry.name, entry.size) }
/// ```
public struct ZipEntry: Equatable, Sendable {
    /// How an entry's contents are stored.
    public enum Method: Equatable, Sendable {
        /// The contents unchanged.
        case stored

        /// A DEFLATE stream.
        case deflated

        /// Another method, by its number, whose contents can't be read.
        case unsupported(UInt16)

        /// Creates a method from its number in the archive.
        ///
        /// - Parameter code: The number, of which 0 and 8 are supported.
        init(code: UInt16) {
            self =
                switch code {
                case 0: .stored
                case 8: .deflated
                default: .unsupported(code)
                }
        }
    }

    /// The path in the archive, as written there.
    public let name: String

    /// How the contents are stored.
    public let method: Method

    /// The CRC-32 of the contents.
    public let checksum: UInt32

    /// The size of the stored data in bytes.
    public let compressedSize: Int

    /// The size of the contents in bytes.
    public let size: Int

    /// The distance in bytes from the start of the archive's file to the entry's own header.
    let headerOffset: Int
}
