// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A checked path of a game file, id's "qpath", relative to the folders the game searches.
///
/// Every path that reaches ``GameFileSystem`` becomes one first, so no path can name a file outside those
/// folders. Archives are searched by ``archiveKey``, which ignores case; folders by ``relativePath``, whose case
/// matters only if the disk's does.
///
/// ```swift
/// GameFilePath("/Maps\\Q3DM1.bsp")?.archiveKey  // "maps/q3dm1.bsp"
/// GameFilePath("../secret")  // nil
/// ```
struct GameFilePath: Equatable, Sendable {
    /// The size of id's buffer for a path in bytes, with its terminating zero (`MAX_ZPATH`, `files.c`).
    static let maximumLength = 256

    /// The path as given, without one leading separator.
    let text: String

    /// Creates a path from text.
    ///
    /// One leading slash or backslash is dropped, as in `FS_FOpenFileRead` (`files.c`), so an absolute path
    /// means one below the game's folders.
    ///
    /// - Parameter text: The path, with either kind of slash. The result is `nil` when it is empty, holds
    ///   `..`, `::` or a zero byte, or has 256 bytes or more.
    init?(_ text: String) {
        var bytes = text.gameBytes[...]
        if let first = bytes.first, Self.isSlash(first) { bytes = bytes.dropFirst() }
        let path = String(gameBytes: bytes)
        guard !bytes.isEmpty, bytes.count < Self.maximumLength, !bytes.contains(0),
            !path.contains(".."), !path.contains("::")
        else { return nil }
        self.text = path
    }

    /// The path in lower case with forward slashes, under which an archive files it.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the path.
    var archiveKey: String { Self.archiveKey(for: text) }

    /// The path with forward slashes, as the disk's file system takes it.
    ///
    /// The game's bytes are read as UTF-8, which is how the disk stores names.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the path.
    var relativePath: String {
        String(gameBytes: text.gameBytes.map { Self.isSlash($0) ? UInt8(ascii: "/") : $0 }).diskText
    }

    /// Returns the form of an archive entry's name that paths are compared in (`FS_FilenameCompare`).
    ///
    /// id also compares `:` as a slash, but its hash table doesn't, so such a name is not found there either.
    ///
    /// - Parameter name: The entry's name.
    /// - Returns: The name in lower case with forward slashes.
    static func archiveKey(for name: String) -> String {
        String(gameBytes: name.gameBytes.map { isSlash($0) ? UInt8(ascii: "/") : $0.lowercasedASCII })
    }

    /// Returns `true` if the path ends in one of some endings, in any case; otherwise, `false`.
    ///
    /// - Parameter endings: The endings in lower case, such as `.cfg`.
    /// - Returns: `true` if one of them matches; otherwise, `false`.
    func hasEnding(in endings: [String]) -> Bool {
        let key = archiveKey
        return endings.contains { key.hasSuffix($0) }
    }

    /// Returns `true` for a slash or backslash; otherwise, `false`.
    ///
    /// - Parameter byte: The byte to test.
    /// - Returns: `true` if the byte separates folders; otherwise, `false`.
    private static func isSlash(_ byte: UInt8) -> Bool { byte == UInt8(ascii: "/") || byte == UInt8(ascii: "\\") }
}

extension String {
    /// The game's bytes read as the UTF-8 text that names files on disk.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    var diskText: String { String(decoding: gameBytes, as: UTF8.self) }

    /// Creates the game's form of a file name on disk, one scalar for each of its UTF-8 bytes.
    ///
    /// - Parameter text: The name or path.
    init(diskText text: String) { self.init(gameBytes: text.utf8) }
}

extension URL {
    /// The path of a file or folder as the console shows it, without a slash at its end.
    var consolePath: String {
        let path = path(percentEncoded: false)
        return String(diskText: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path)
    }

    /// A Boolean value that indicates whether there is a folder at the location, links followed.
    var isFolder: Bool {
        (try? resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// A Boolean value that indicates whether there is a file at the location that isn't a folder, links followed.
    var isFile: Bool {
        // Most searches end in a miss, and following the links of a path costs a question for each folder in it.
        guard FileManager.default.fileExists(atPath: path(percentEncoded: false)) else { return false }
        return (try? resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
    }

    /// The names of the folders that lead to the location, in lower case, with every link followed.
    ///
    /// The end of the path need not exist: links are followed in the part that does.
    private var resolvedComponents: [String] {
        var existing = standardizedFileURL
        var missing: [String] = []
        while !existing.isFolder, !existing.isFile, existing.pathComponents.count > 1 {
            missing.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        let resolved = existing.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return (resolved + missing).map { $0.lowercased() }
    }

    /// Returns `true` if the location is a folder or lies inside it, links followed; otherwise, `false`.
    ///
    /// - Parameter folder: The folder, which need not exist.
    /// - Returns: `true` if the location can't be reached without passing through `folder`; otherwise, `false`.
    func isWithin(_ folder: URL) -> Bool { resolvedComponents.starts(with: folder.resolvedComponents) }
}
