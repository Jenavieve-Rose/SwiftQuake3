// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A folder of loose files in the search path, such as `baseq3` (`directory_t`, `files.c`).
///
/// It is one game's folder in one of the places ``GameFolders`` names. ``SearchPath`` looks for archives in it,
/// and for loose files after them. Names on disk become game text with one scalar for each UTF-8 byte.
///
/// ```swift
/// let folder = GameFolder(root: installation, name: "baseq3")
/// let archives = folder.files(withExtension: ".pk3")
/// ```
struct GameFolder: Equatable {
    /// The most names a listing has (`MAX_FOUND_FILES - 1`, `unix_shared.c`).
    static let listingLimit = 0xFFF

    /// The folder that holds the game's folder.
    let root: URL

    /// The game folder's name.
    let name: String

    /// The folder's location.
    var url: URL { root.appending(path: name.diskText, directoryHint: .isDirectory) }

    /// The folder's path, as the console shows it.
    var consolePath: String { "\(root.consolePath)/\(name)" }

    /// Returns the location a path has in the folder, whether or not there is a file.
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The location.
    func url(of path: GameFilePath) -> URL { url.appending(path: path.relativePath) }

    /// Returns the names of the files directly in a folder below this one (`Sys_ListFiles`, `unix_shared.c`).
    ///
    /// Names are in byte order, so a listing doesn't depend on the disk.
    ///
    /// - Parameters:
    ///   - fileExtension: The text names must end in, in any case. Empty matches every name, and `/` asks for
    ///     folders instead of files.
    ///   - path: The path of the folder to list. Empty means this one.
    /// - Returns: The names, at most ``listingLimit`` of them.
    func files(withExtension fileExtension: String, in path: String = "") -> [String] {
        let folder = path.isEmpty ? url : url.appending(path: GamePath.withSlashes(path).diskText)
        let wantsFolders = fileExtension == "/"
        let ending = wantsFolders ? "" : fileExtension.lowercasedASCII
        let matches = Self.names(in: folder).lazy.filter { name in
            let item = folder.appending(path: name.diskText)
            return name.lowercasedASCII.hasSuffix(ending) && (wantsFolders ? item.isFolder : item.isFile)
        }
        return Array(matches.prefix(Self.listingLimit))
    }

    /// Returns the paths of all files and folders at any depth that match a pattern (`Sys_ListFilteredFiles`).
    ///
    /// Like id's, the path of something directly in this folder starts with a slash.
    ///
    /// - Parameter filter: The pattern.
    /// - Returns: The paths, at most ``listingLimit`` of them, with a folder after its contents.
    func paths(matching filter: PathFilter) -> [String] {
        var found: [String] = []
        addPaths(matching: filter, in: url, named: "", insideOf: [], to: &found)
        return found
    }

    /// Adds the paths below one folder that match a pattern.
    ///
    /// - Parameters:
    ///   - filter: The pattern.
    ///   - folder: The folder's location.
    ///   - prefix: The folder's path from this game folder. Empty means the game folder itself.
    ///   - parents: The locations of the folders around it, which a link back to one of them must not enter again.
    ///   - found: The paths so far.
    private func addPaths(
        matching filter: PathFilter, in folder: URL, named prefix: String, insideOf parents: [URL],
        to found: inout [String]
    ) {
        let location = folder.resolvingSymlinksInPath()
        guard !parents.contains(location) else { return }
        for name in Self.names(in: folder) where found.count < Self.listingLimit {
            let item = folder.appending(path: name.diskText)
            if item.isFolder {
                let itemPath = prefix.isEmpty ? name : "\(prefix)/\(name)"
                addPaths(matching: filter, in: item, named: itemPath, insideOf: parents + [location], to: &found)
            }
            let path = "\(prefix)/\(name)"
            if found.count < Self.listingLimit, filter.matches(path) { found.append(path) }
        }
    }

    /// Returns the names of everything in a folder.
    ///
    /// - Parameter folder: The folder's location.
    /// - Returns: The names in byte order; empty when there is no such folder.
    static func names(in folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names.map { String(diskText: $0) }.sorted { $0.gameBytes.lexicographicallyPrecedes($1.gameBytes) }
    }
}

/// A pattern that picks files by their whole path, as `fdir` uses it (`Com_FilterPath`, `common.c`).
///
/// ```swift
/// PathFilter("maps\\*.bsp").matches("maps/q3dm1.bsp")  // true
/// ```
struct PathFilter {
    /// The size of id's buffers in bytes, without the terminating zero, beyond which text is ignored.
    private static let comparedLength = GamePath.maximumLength - 1

    /// The pattern with one kind of separator.
    private let pattern: WildcardPattern

    /// Creates a pattern.
    ///
    /// - Parameter text: The pattern as typed at the console.
    init(_ text: String) { pattern = WildcardPattern(Self.compared(text)) }

    /// Returns `true` if the pattern matches the start of a path; otherwise, `false`.
    ///
    /// - Parameter path: The path to test.
    /// - Returns: `true` if the path matches; otherwise, `false`.
    func matches(_ path: String) -> Bool { pattern.matches(Self.compared(path)) }

    /// Returns the part of a text that id compares, with one kind of separator.
    ///
    /// - Parameter text: A pattern or path.
    /// - Returns: The first 63 bytes.
    private static func compared(_ text: String) -> String {
        String(gameBytes: GamePath.withSlashes(text).gameBytes.prefix(comparedLength))
    }
}
