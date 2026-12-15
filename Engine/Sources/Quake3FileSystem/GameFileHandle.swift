// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The number of an open file, as the bytecode modules hold it (`fileHandle_t`, `q_shared.h`).
///
/// ``GameFileSystem/open(_:for:)`` gives them out. Every module shares the same numbers, and a closed file's
/// number is used again.
///
/// ```swift
/// if let file = try files.open("botfiles/match.c", for: .reading) { try files.close(file.handle) }
/// ```
public struct GameFileHandle: RawRepresentable, Equatable, Hashable, Sendable {
    /// The number, 1 to 63 for an open file.
    ///
    /// Modules use 0 for no file.
    public let rawValue: Int32

    /// Creates a handle from a number a module passed.
    ///
    /// - Parameter rawValue: The number, which need not be that of an open file.
    public init(rawValue: Int32) { self.rawValue = rawValue }
}

/// What a file is opened for, with the modules' numbers (`fsMode_t`, `q_shared.h`).
///
/// ```swift
/// let log = try files.open("games.log", for: .appending)
/// ```
public enum GameFileMode: Int32, Sendable {
    /// Reading from anywhere in the search path.
    case reading

    /// Writing a new saved file, in place of any that is there.
    case writing

    /// Writing after the end of a saved file.
    case appending

    /// The same as ``appending``: every write goes to the system at once in either mode.
    case appendingSynchronously
}

/// The point a seek counts from, with the modules' numbers (`fsOrigin_t`, `q_shared.h`).
///
/// ```swift
/// try files.seek(file, to: 0, from: .start)
/// ```
public enum GameFileOrigin: Int32, Sendable {
    /// The current position.
    case current

    /// The end of the file.
    case end

    /// The start of the file.
    case start
}

/// An open file (`fileHandleData_t`, `files.c`).
///
/// ``FileSystemState`` keeps one for each handle. A file in an archive is inflated as it is read; a loose one
/// is read or written directly.
///
/// ```swift
/// var file = OpenGameFile(name: "games.log", length: 0, mode: .appending, source: .loose(handle))
/// _ = try file.write(Array("InitGame\n".utf8))
/// ```
struct OpenGameFile {
    /// Where the contents come from or go to.
    enum Source {
        /// A file in an archive, and the reader that has reached some position in it.
        case archive(ZipArchive, ZipEntryReader)

        /// A file on disk.
        case loose(FileHandle)
    }

    /// The path the file was opened by.
    let name: String

    /// The size in bytes when the file was opened for reading, or 0.
    let length: Int

    /// What the file was opened for.
    let mode: GameFileMode

    /// Where the contents come from or go to.
    var source: Source

    /// A Boolean value that indicates whether the file was opened as `FS_FOpenFileRead` opens one, without the size
    /// that `FS_FOpenFileByMode` records.
    var isKeptOnRestart = false

    /// A Boolean value that indicates whether ``GameFileSystem/restart(folders:checksumFeed:)`` closes the file.
    ///
    /// id closes the files that have a size, which are those `FS_FOpenFileByMode` opened for reading
    /// (`FS_Shutdown`).
    var closesOnRestart: Bool { length > 0 && !isKeptOnRestart }

    /// Reads the next bytes (`FS_Read`).
    ///
    /// - Parameter count: The most bytes to read. Zero or less reads nothing.
    /// - Returns: The bytes, fewer than `count` at the end; none when the file was opened for writing.
    /// - Throws: `MalformedDataError` when the file is in a damaged archive.
    mutating func read(upTo count: Int) throws(MalformedDataError) -> [UInt8] {
        switch source {
        case .archive(let archive, var reader):
            let bytes = try reader.read(upTo: count)
            source = .archive(archive, reader)
            return bytes
        case .loose(let handle):
            guard mode == .reading, count > 0, let end = Self.size(of: handle) else { return [] }
            let left = end - position
            guard left > 0, let bytes = try? handle.read(upToCount: min(count, left)) else { return [] }
            return [UInt8](bytes)
        }
    }

    /// Writes bytes at the position, or at the end when appending (`FS_Write`).
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The number of bytes written, 0 when the disk refused or the file was opened for reading.
    /// - Throws: `EngineError.drop(_:)` when the file is in an archive.
    func write(_ bytes: [UInt8]) throws(EngineError) -> Int {
        guard case .loose(let handle) = source else { throw .drop("FS_FileForHandle: can't get FILE on zip file") }
        guard mode != .reading else { return 0 }
        do {
            if mode != .writing { try handle.seekToEnd() }
            try handle.write(contentsOf: bytes)
            return bytes.count
        } catch {
            return 0
        }
    }

    /// The distance in bytes from the start of the file to the next byte (`FS_FTell`).
    var position: Int {
        switch source {
        case .archive(_, let reader): reader.position
        case .loose(let handle): Int(clamping: (try? handle.offset()) ?? 0)
        }
    }

    /// Moves to another position (`FS_Seek`).
    ///
    /// id's two oddities stay, because mods were written against them. In an archive the offset counts from the
    /// start whatever the origin, and the result is how far it got. A loose file being read is moved twice, so
    /// an offset from the current position counts double.
    ///
    /// - Parameters:
    ///   - offset: The distance in bytes from `origin`.
    ///   - origin: The point to count from.
    /// - Returns: 0 for success and -1 for failure in a loose file; the new position in an archive.
    /// - Throws: `MalformedDataError` when the file is in a damaged archive.
    mutating func seek(to offset: Int, from origin: GameFileOrigin) throws(MalformedDataError) -> Int {
        switch source {
        case .archive(let archive, let current):
            guard offset >= 0 else { return -1 }
            var reader = try ZipEntryReader(of: current.entry, in: archive.file)
            var left = offset
            while left > 0, !reader.isAtEnd { left -= try reader.read(upTo: min(left, 1 << 16)).count }
            source = .archive(archive, reader)
            return reader.position
        case .loose(let handle):
            let results = (0..<(mode == .reading ? 2 : 1)).map { _ in Self.move(handle, to: offset, from: origin) }
            return results.last == true ? 0 : -1
        }
    }

    /// Moves once to another position in a file on disk.
    ///
    /// - Parameters:
    ///   - handle: The open file.
    ///   - offset: The distance in bytes from `origin`.
    ///   - origin: The point to count from.
    /// - Returns: `true` if the file moved; `false` if the position lies before its start or the system refused.
    private static func move(_ handle: FileHandle, to offset: Int, from origin: GameFileOrigin) -> Bool {
        let base: Int? =
            switch origin {
            case .current: (try? handle.offset()).map { Int(clamping: $0) }
            case .end: size(of: handle)
            case .start: 0
            }
        guard let base, base + offset >= 0 else { return false }
        return (try? handle.seek(toOffset: UInt64(base + offset))) != nil
    }

    /// Returns the size of a file on disk, without moving in it.
    ///
    /// - Parameter handle: The open file.
    /// - Returns: The size in bytes, or `nil` when the file can't be measured.
    private static func size(of handle: FileHandle) -> Int? {
        guard let position = try? handle.offset(), let end = try? handle.seekToEnd(),
            (try? handle.seek(toOffset: position)) != nil
        else { return nil }
        return Int(clamping: end)
    }
}
