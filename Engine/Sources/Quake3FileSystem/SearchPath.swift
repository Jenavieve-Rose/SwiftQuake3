// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The places the game looks for a file, in order (`fs_searchpaths`, `files.c`).
///
/// Saved files come before the player's data, the running game before the base game, and in each game folder
/// archives before loose files. Among archives the last name in alphabetical order comes first, so `pak8.pk3`
/// overrides `pak0.pk3`. ``GameFileSystem`` builds a new one whenever the game changes.
///
/// ```swift
/// let searchPath = SearchPath(folders, feed: 0)
/// for case .archive(let archive) in searchPath.places { print(archive.consolePath) }
/// ```
struct SearchPath {
    /// One place to look.
    enum Place {
        /// The files in an archive.
        case archive(GameArchive)

        /// The loose files of a game folder.
        case folder(GameFolder)
    }

    /// The most archives read from one folder (`MAX_PAKFILES`, `files.c`).
    private static let archiveLimit = 1024

    /// The places, the first one to look in first.
    private(set) var places: [Place] = []

    /// The folder that saved files go to: the running game's, inside ``GameFolders/saved``.
    let savedFolder: GameFolder

    /// What was wrong with each archive that had to be left out.
    private(set) var problems: [MalformedDataError] = []

    /// Opens every archive and puts the places in order (`FS_Startup`).
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - feed: The server's number for the running map, for the pure checksums.
    init(_ folders: GameFolders, feed: Int32) {
        savedFolder = GameFolder(root: folders.saved, name: folders.games.last ?? BaseGame.directoryName)
        for game in folders.games {
            for root in folders.roots { add(GameFolder(root: root, name: game), feed: feed) }
        }
    }

    /// The archives in the order they are searched.
    ///
    /// - Complexity: O(*n*), where *n* is the number of places.
    var archives: [GameArchive] {
        places.compactMap { if case .archive(let archive) = $0 { archive } else { nil } }
    }

    /// Puts a game folder and its archives in front of the other places (`FS_AddGameDirectory`).
    ///
    /// - Parameters:
    ///   - folder: The folder. One that is there already is left where it is.
    ///   - feed: The server's number for the running map.
    private mutating func add(_ folder: GameFolder, feed: Int32) {
        let isKnown = places.contains { place in
            guard case .folder(let known) = place else { return false }
            return known.consolePath.matchesIgnoringCase(folder.consolePath)
        }
        if isKnown { return }
        places.insert(.folder(folder), at: 0)
        let names = folder.files(withExtension: ".pk3").sorted { GamePath.compare($0, $1) == .orderedAscending }
        for name in names.prefix(Self.archiveLimit) {
            do {
                let archive = try GameArchive(
                    at: folder.url.appending(path: name.diskText), shownAs: "\(folder.consolePath)/\(name)",
                    gameFolder: folder.name, feed: feed)
                places.insert(.archive(archive), at: 0)
            } catch {
                problems.append(error)
            }
        }
    }

    /// Adds reasons to count an archive as used.
    ///
    /// - Parameters:
    ///   - references: The reasons.
    ///   - index: The archive's position in ``places``.
    mutating func addReferences(_ references: ArchiveReferences, toPlaceAt index: Int) {
        guard case .archive(var archive) = places[index] else { return }
        archive.references.formUnion(references)
        places[index] = .archive(archive)
    }

    /// Takes away reasons to count archives as used (`FS_ClearPakReferences`).
    ///
    /// - Parameter references: The reasons to take from every archive.
    mutating func removeReferences(_ references: ArchiveReferences) {
        places = places.map { place in
            guard case .archive(var archive) = place else { return place }
            archive.references.subtract(references)
            return .archive(archive)
        }
    }

    /// Moves a server's archives to the front, in the server's order (`FS_ReorderPurePaks`).
    ///
    /// - Parameter checksums: The checksums of the archives the server allows, in its search order.
    /// - Returns: `true` if any of them is here; otherwise, `false`.
    mutating func moveToFront(archivesWithChecksums checksums: [UInt32]) -> Bool {
        var sortedCount = 0
        for checksum in checksums {
            let index = places[sortedCount...].firstIndex { place in
                if case .archive(let archive) = place { archive.checksum == checksum } else { false }
            }
            guard let index else { continue }
            places.insert(places.remove(at: index), at: sortedCount)
            sortedCount += 1
        }
        return sortedCount > 0
    }
}
