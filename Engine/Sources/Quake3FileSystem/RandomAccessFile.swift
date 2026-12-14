// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Synchronization

/// A file that stays open and is read from any position, by several tasks at once.
///
/// An archive keeps one for as long as it is mounted, so replacing the file on disk can't mix two versions.
/// It is a class because it owns the open file, which closes when the last archive that uses it goes away.
///
/// ```swift
/// let file = try RandomAccessFile(at: url, name: "baseq3/pak0.pk3")
/// let signature = try file.read(at: 0, count: 4, for: "header")
/// ```
final class RandomAccessFile: Sendable {
    /// The file's name for error messages.
    let name: String

    /// The file's size in bytes when it was opened.
    let size: Int

    /// The open file, whose position only one read may use at a time.
    private let handle: Mutex<FileHandle>

    /// Opens a file.
    ///
    /// - Parameters:
    ///   - url: The file's location.
    ///   - name: The file's name for error messages.
    /// - Throws: `MalformedDataError` when the file can't be opened or measured.
    init(at url: URL, name: String) throws(MalformedDataError) {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            size = Int(clamping: try handle.seekToEnd())
            self.handle = Mutex(handle)
            self.name = name
        } catch {
            throw MalformedDataError(file: name, offset: 0, reason: "can't be opened")
        }
    }

    /// Reads part of the file.
    ///
    /// - Parameters:
    ///   - offset: The distance in bytes from the start of the file to the part.
    ///   - count: The part's size in bytes.
    ///   - section: The part's name, for error messages.
    /// - Returns: Exactly `count` bytes.
    /// - Throws: `MalformedDataError` when the part does not lie inside the file or can't be read.
    func read(at offset: Int, count: Int, for section: String) throws(MalformedDataError) -> Data {
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            throw MalformedDataError(
                file: name, section: section, offset: offset, reason: "\(count) bytes lie outside its \(size) bytes")
        }
        let bytes = handle.withLock { handle in
            do {
                try handle.seek(toOffset: UInt64(offset))
                return try handle.read(upToCount: count) ?? Data()
            } catch {
                return Data()
            }
        }
        guard bytes.count == count else {
            throw MalformedDataError(file: name, section: section, offset: offset, reason: "can't be read")
        }
        return bytes
    }
}
