// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Synchronization

/// A mod the player can switch to, as the mods menu lists it.
///
/// ``GameFileSystem/mods()`` makes them.
///
/// ```swift
/// for mod in files.mods() { menu.add(mod.title, value: mod.folder) }
/// ```
public struct GameMod: Equatable, Sendable {
    /// The mod's folder, the value for `fs_game`.
    public let folder: String

    /// The start of the mod's `description.txt`, or the folder's name when it has none.
    public let title: String
}

/// Listing files and mods.
extension GameFileSystem {
    /// Returns the names of the files in a folder, from every place in the search path (`FS_ListFiles`).
    ///
    /// The rules are id's: archives also give files up to two folders further down, and any folder whose path
    /// only begins with `folder`. A name that several places have is listed once. On a pure server loose files
    /// and other archives are left out.
    ///
    /// ```swift
    /// files.listFiles(in: "maps", extension: ".bsp")  // ["q3dm0.bsp", "q3dm1.bsp", …]
    /// ```
    ///
    /// - Parameters:
    ///   - folder: The folder's path. Empty means the top.
    ///   - fileExtension: The text names must end in, in any case. Empty matches everything, and `/` lists
    ///     folders.
    /// - Returns: The names relative to `folder`, at most 4,095, in search order.
    public func listFiles(in folder: String, extension fileExtension: String = "") -> [String] {
        state.withLock { state in
            let query = FolderQuery(folder, ending: fileExtension)
            return state.list(
                archived: { query.names(in: $0) }, loose: { $0.files(withExtension: fileExtension, in: folder) })
        }
    }

    /// Returns the paths of all files that match a pattern, sorted (`FS_NewDir_f`).
    ///
    /// ```swift
    /// files.listFiles(matching: "*q3dm*.bsp")  // ["maps/q3dm0.bsp", …]
    /// ```
    ///
    /// - Parameter pattern: The pattern for the whole path, with `*`, `?` and `[a-z]`.
    /// - Returns: The paths in alphabetical order, at most 4,095.
    public func listFiles(matching pattern: String) -> [String] {
        let filter = PathFilter(pattern)
        let paths = state.withLock { state in
            state.list(
                archived: { $0.zip.entries.map(\.name.lowercasedASCII).filter(filter.matches) },
                loose: { $0.paths(matching: filter) })
        }
        return paths.sorted { GamePath.compare($0, $1) == .orderedAscending }.map(GamePath.withSlashes)
    }

    /// Returns the mods the player has: folders beside `baseq3` with an archive in them (`FS_GetModList`).
    ///
    /// - Returns: The mods, those among the saved files first, each once.
    public func mods() -> [GameMod] {
        let folders = folders
        let searched = [folders.saved, folders.data] + [folders.disc].compactMap(\.self)
        var seen: Set<String> = [BaseGame.directoryName]
        var mods: [GameMod] = []
        for root in searched {
            for name in GameFolder.names(in: root) where !name.hasPrefix(".") {
                guard root.appending(path: name.diskText).isFolder, seen.insert(name.lowercasedASCII).inserted,
                    searched.contains(where: { !GameFolder(root: $0, name: name).files(withExtension: ".pk3").isEmpty })
                else { continue }
                mods.append(GameMod(folder: name, title: Self.title(ofMod: name, in: [folders.saved, folders.data])))
            }
        }
        return mods
    }

    /// The most bytes of a mod's description that are shown (`FS_GetModList`).
    private static let titleLength = 48

    /// Returns a mod's title.
    ///
    /// - Parameters:
    ///   - name: The mod's folder.
    ///   - roots: The folders that may hold the mod's folder. id never finds a description on the disc.
    /// - Returns: The start of the first `description.txt` found, or `name` when there is none or it is empty.
    private static func title(ofMod name: String, in roots: [URL]) -> String {
        let files = roots.lazy.map { $0.appending(path: "\(name.diskText)/description.txt") }
        guard let file = files.first(where: \.isFile), let handle = try? FileHandle(forReadingFrom: file),
            let bytes = try? handle.read(upToCount: titleLength), !bytes.isEmpty
        else { return name }
        return String(gameBytes: bytes.prefix { $0 != 0 })
    }
}

extension FileSystemState {
    /// Returns names from every allowed place, each once whatever its case (`FS_ListFilteredFiles`).
    ///
    /// - Parameters:
    ///   - archived: The closure that returns the names an archive gives.
    ///   - loose: The closure that returns the names a game folder gives. It isn't called on a pure server.
    /// - Returns: The names in search order, at most ``GameFolder/listingLimit``.
    fileprivate func list(
        archived: (GameArchive) -> [String], loose: (GameFolder) -> [String]
    ) -> [String] {
        var seen: Set<String> = []
        var names: [String] = []
        for place in searchPath.places {
            let found =
                switch place {
                case .archive(let archive): isAllowed(archive) ? archived(archive) : []
                case .folder(let folder): allowedChecksums.isEmpty ? loose(folder) : []
                }
            for name in found where names.count < GameFolder.listingLimit {
                if seen.insert(name.lowercasedASCII).inserted { names.append(name) }
            }
        }
        return names
    }
}

/// The test for an archive's files that belong in a folder's listing (`FS_ListFilteredFiles`, `files.c`).
///
/// ```swift
/// FolderQuery("maps", ending: ".bsp").names(in: archive)
/// ```
private struct FolderQuery {
    /// How many more separators than the folder's own path a file's path may have.
    private static let greatestDepth = 2

    /// The folder's path in lower case, without a separator at its end.
    private let folder: [UInt8]

    /// The number of separators in the folder's path as given.
    private let depth: Int

    /// The text names must end in, in lower case.
    private let ending: [UInt8]

    /// Creates a test.
    ///
    /// - Parameters:
    ///   - folder: The folder's path.
    ///   - ending: The text names must end in, in any case.
    init(_ folder: String, ending: String) {
        let bytes = folder.lowercasedASCII.gameBytes
        depth = bytes.count(where: Self.isSlash)
        self.folder = bytes.last.map(Self.isSlash) == true ? bytes.dropLast() : bytes
        self.ending = ending.lowercasedASCII.gameBytes
    }

    /// Returns the names an archive gives for the folder.
    ///
    /// - Parameter archive: The archive.
    /// - Returns: The names in lower case, relative to the folder, in the order of the archive's directory.
    func names(in archive: GameArchive) -> [String] {
        archive.zip.entries.compactMap { entry in
            let name = entry.name.lowercasedASCII.gameBytes
            let parentLength = name.lastIndex(where: Self.isSlash) ?? 0
            guard name.count(where: Self.isSlash) - depth <= Self.greatestDepth, folder.count <= parentLength,
                name.starts(with: folder), name.suffix(ending.count).elementsEqual(ending)
            else { return nil }
            return String(gameBytes: name.dropFirst(folder.isEmpty ? 0 : folder.count + 1))
        }
    }

    /// Returns `true` for a slash or backslash; otherwise, `false`.
    ///
    /// - Parameter byte: The byte to test.
    /// - Returns: `true` if the byte separates folders; otherwise, `false`.
    private static func isSlash(_ byte: UInt8) -> Bool { byte == UInt8(ascii: "/") || byte == UInt8(ascii: "\\") }
}
