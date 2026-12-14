// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation

/// Everything ``GameFileSystem`` keeps behind its lock.
///
/// It holds the rules; the class around it only takes the lock and reads files. ``start()`` builds the search
/// path and the rest looks things up in it.
///
/// ```swift
/// var state = try FileSystemState(folders: folders, feed: 0)
/// let location = state.locate(path)
/// ```
struct FileSystemState {
    /// Where a file was found.
    enum Location {
        /// In an archive.
        case archive(ZipArchive, ZipEntry)

        /// In a folder.
        case loose(URL)
    }

    /// The endings of the loose files a pure server's client may still read: settings, menus, demos and
    /// journals (`FS_FOpenFileRead`, `files.c`).
    private static let endingsAllowedWhenPure = [
        ".cfg", ".menu", ".game", ".dm_\(EngineIdentity.networkProtocolVersion)", ".dat",
    ]

    /// The most notices kept until someone takes them.
    private static let noticeLimit = 64

    /// The settings the search path was built from.
    private(set) var folders: GameFolders

    /// The server's number for the running map, which the pure checksums depend on (`fs_checksumFeed`).
    private(set) var feed: Int32

    /// The places to look for files.
    private(set) var searchPath: SearchPath

    /// The checksums of the only archives a pure server allows, or an empty array when all are (`fs_serverPaks`).
    private(set) var allowedChecksums: [UInt32] = []

    /// A Boolean value that indicates whether a server's order was ever applied (`fs_reordered`).
    private var wasReordered = false

    /// The number of archived files counted at every start so far, which the start message shows (`fs_packFiles`).
    private var countedFiles = 0

    /// The open files, by handle.
    var openFiles: [GameFileHandle: OpenGameFile] = [:]

    /// What id's code would have printed since the last ``takeNotices()``.
    private var notices: [ConsoleNotice] = []

    /// Opens the game's files (`FS_InitFilesystem`).
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - feed: The server's number for the running map.
    /// - Throws: `EngineError.fatal(_:)` when `default.cfg` is missing, which means the folders are wrong, and
    ///   what ``GameFolders/validate()`` throws.
    init(folders: GameFolders, feed: Int32) throws(EngineError) {
        try folders.validate()
        self.folders = folders
        self.feed = feed
        searchPath = SearchPath(folders, feed: feed)
        announceStart()
        guard hasDefaultConfiguration() else { throw Self.missingConfiguration }
    }

    /// The error of a game without its first script.
    private static let missingConfiguration = EngineError.fatal("Couldn't load default.cfg")

    /// Opens the files again, for another game or map (`FS_Restart`).
    ///
    /// Files being read are closed, files being written stay open, and no archive counts as used any more.
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - feed: The server's number for the running map.
    /// - Throws: `EngineError.drop(_:)` when the new game can't run. The files of the game before are open again
    ///   then, with every archive allowed. `EngineError.fatal(_:)` when that fails too.
    mutating func restart(folders: GameFolders, feed: Int32) throws(EngineError) {
        try folders.validate()
        openFiles = openFiles.filter { !$0.value.closesOnRestart }
        let previous = self.folders
        start(folders, feed: feed)
        if hasDefaultConfiguration() { return }
        allowedChecksums = []
        start(previous, feed: feed)
        guard hasDefaultConfiguration() else { throw Self.missingConfiguration }
        throw .drop("Invalid game folder")
    }

    /// Builds the search path (`FS_Startup`).
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - feed: The server's number for the running map.
    private mutating func start(_ folders: GameFolders, feed: Int32) {
        self.folders = folders
        self.feed = feed
        searchPath = SearchPath(folders, feed: feed)
        if !allowedChecksums.isEmpty {
            wasReordered = searchPath.moveToFront(archivesWithChecksums: allowedChecksums)
        }
        announceStart()
    }

    /// Notes the search path and the archives that were left out.
    private mutating func announceStart() {
        let lines = String(repeating: "-", count: 22)
        countedFiles += searchPath.archives.reduce(0) { $0 + $1.zip.entries.count }
        note("----- FS_Startup -----\n\(searchPathText)\(lines)\n\(countedFiles) files in pk3 files\n")
        for problem in searchPath.problems { note("WARNING: skipped an archive: \(problem)\n") }
    }

    /// Returns `true` if the game's first script can be read and isn't empty; otherwise, `false`.
    ///
    /// - Returns: `true` if the folders hold a game; otherwise, `false`.
    private mutating func hasDefaultConfiguration() -> Bool {
        guard let path = GameFilePath("default.cfg"), let location = locate(path) else { return false }
        switch location {
        case .archive(_, let entry): return entry.size > 0
        case .loose(let url): return ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        }
    }

    /// Finds a file to read, and counts its archive as used (`FS_FOpenFileRead`).
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The first place that has the file and is allowed, or `nil`.
    mutating func locate(_ path: GameFilePath) -> Location? {
        // The player's CD key is nobody's business, least of all a downloaded mod's.
        if path.archiveKey.contains("q3key") { return nil }
        let isLooseAllowed = allowedChecksums.isEmpty || path.hasEnding(in: Self.endingsAllowedWhenPure)
        for (index, place) in searchPath.places.enumerated() {
            switch place {
            case .archive(let archive):
                guard isAllowed(archive), let entry = archive.entry(for: path) else { continue }
                searchPath.addReferences(ArchiveReferences(reading: path), toPlaceAt: index)
                return .archive(archive.zip, entry)
            case .folder(let folder):
                let url = folder.url(of: path)
                if isLooseAllowed, url.isFile { return .loose(url) }
            }
        }
        return nil
    }

    /// Returns `true` if any place has a file, allowed or not; otherwise, `false`.
    ///
    /// - Parameter path: The file's path.
    /// - Returns: `true` if the file exists; otherwise, `false`.
    func exists(_ path: GameFilePath) -> Bool {
        searchPath.places.contains { place in
            switch place {
            case .archive(let archive): archive.entry(for: path) != nil
            case .folder(let folder): folder.url(of: path).isFile
            }
        }
    }

    /// Returns `true` if files may be read from an archive; otherwise, `false` (`FS_PakIsPure`).
    ///
    /// - Parameter archive: The archive.
    /// - Returns: `true` unless a pure server left the archive out.
    func isAllowed(_ archive: GameArchive) -> Bool {
        allowedChecksums.isEmpty || allowedChecksums.contains(archive.checksum)
    }

    /// Limits reading to a server's archives, or ends the limit (`FS_PureServerSetLoadedPaks`).
    ///
    /// - Parameter checksums: The checksums of the allowed archives in the server's order. Empty allows all.
    /// - Throws: `EngineError` when the limit ends and the files can't be opened again.
    mutating func allowOnly(_ checksums: [UInt32]) throws(EngineError) {
        allowedChecksums = checksums
        if checksums.isEmpty, wasReordered { try restart(folders: folders, feed: feed) }
    }

    /// Takes away reasons to count archives as used.
    ///
    /// - Parameter references: The reasons.
    mutating func removeReferences(_ references: ArchiveReferences) { searchPath.removeReferences(references) }

    /// The places and the open files, as the `path` command lists them (`FS_Path_f`).
    ///
    /// - Complexity: O(*n*), where *n* is the number of places and open files.
    var searchPathText: String {
        var text = "Current search path:\n"
        for place in searchPath.places {
            switch place {
            case .folder(let folder): text += "\(folder.consolePath)\n"
            case .archive(let archive):
                text += "\(archive.consolePath) (\(archive.zip.entries.count) files)\n"
                if !allowedChecksums.isEmpty { text += "    \(isAllowed(archive) ? "" : "not ")on the pure list\n" }
            }
        }
        let files = openFiles.sorted { $0.key.rawValue < $1.key.rawValue }
        return text + "\n" + files.map { "handle \($0.key.rawValue): \($0.value.name)\n" }.joined()
    }

    /// Adds something for the console.
    ///
    /// Nothing is added once too many wait, so code that never prints them can't fill the memory.
    ///
    /// - Parameter text: The text, with its line break.
    mutating func note(_ text: String) {
        if notices.count < Self.noticeLimit { notices.append(ConsoleNotice(text)) }
    }

    /// Returns the waiting notices and forgets them.
    ///
    /// - Returns: The notices in the order they arose.
    mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }
}
