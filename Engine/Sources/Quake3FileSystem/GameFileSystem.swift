// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Commands
public import Quake3Foundation
import Synchronization

/// The game's files: the player's PK3 archives and loose files as one tree, and a folder to save to (`files.c`).
///
/// The host opens one at launch and hands it to whatever loads files. A path such as `maps/q3dm1.bsp` is looked
/// up in every place of the search path, with case ignored in archives, and the first match wins. The player's
/// own folder is only ever read: ``save(_:to:)`` and handles opened for writing go to ``GameFolders/saved``.
///
/// It is a class because there is one set of open files and archives in use, which the server, the client and
/// loading tasks share. All of it is safe to call from any task; reading inflates outside the lock, so several
/// files load at once. What id's code would print waits in ``takeNotices()``.
///
/// ```swift
/// let files = try GameFileSystem(folders: folders)
/// if let bytes = try files.contents(of: "maps/q3dm1.bsp") { load(bytes) }
/// ```
public final class GameFileSystem: Sendable {
    /// The search path, the open files and the pure server's rules.
    let state: Mutex<FileSystemState>

    /// Opens the game's archives (`FS_InitFilesystem`).
    ///
    /// Archives that can't be read are left out with a notice.
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - checksumFeed: The server's number for the running map, 0 before there is one.
    /// - Throws: `EngineError.fatal(_:)` when there is no `default.cfg`, or when saved files would land among
    ///   the player's data; `EngineError.drop(_:)` when a game's name isn't the name of a folder.
    public init(folders: GameFolders, checksumFeed: Int32 = 0) throws(EngineError) {
        state = Mutex(try FileSystemState(folders: folders, feed: checksumFeed))
    }

    /// The settings in use, which after a failed ``restart(folders:checksumFeed:)`` are the ones before it.
    public var folders: GameFolders { state.withLock { $0.folders } }

    /// The server's number for the running map, which the pure checksums depend on.
    public var checksumFeed: Int32 { state.withLock { $0.feed } }

    /// Opens the files again, for another game or map (`FS_Restart`).
    ///
    /// Files being read are closed, files being written stay open, and no archive counts as used any more.
    ///
    /// ```swift
    /// var folders = files.folders
    /// folders.game = "missionpack"
    /// try files.restart(folders: folders, checksumFeed: feed)
    /// ```
    ///
    /// - Parameters:
    ///   - folders: Where the files are and which game is running.
    ///   - checksumFeed: The server's number for the running map.
    /// - Throws: `EngineError.drop(_:)` when the new game can't run, with the one before still open, and
    ///   `EngineError.fatal(_:)` when nothing can be opened.
    public func restart(folders: GameFolders, checksumFeed: Int32) throws(EngineError) {
        try state.withLock { state throws(EngineError) in try state.restart(folders: folders, feed: checksumFeed) }
    }

    /// Reads a whole file (`FS_ReadFile`).
    ///
    /// A leading slash is ignored. On a pure server only the server's archives are searched, and loose files
    /// only for settings, menus, demos and journals.
    ///
    /// ```swift
    /// guard let script = try files.contents(of: "default.cfg") else { return }
    /// ```
    ///
    /// - Parameter path: The file's path below the game's folders, with either kind of slash.
    /// - Returns: The contents, or `nil` when there is no such file or the path is not allowed.
    /// - Throws: `MalformedDataError` when the file is in a damaged archive.
    public func contents(of path: String) throws(MalformedDataError) -> [UInt8]? {
        guard let path = GameFilePath(path) else { return nil }
        switch state.withLock({ $0.locate(path) }) {
        case .archive(let archive, let entry): return try archive.contents(of: entry)
        case .loose(let url): return (try? Data(contentsOf: url)).map { [UInt8]($0) }
        case nil: return nil
        }
    }

    /// Counts the archive a file would be read from as used, without reading it.
    ///
    /// ```swift
    /// files.touch("models/players/sarge/head.md3")
    /// ```
    ///
    /// - Parameter path: The file's path.
    public func touch(_ path: String) {
        guard let path = GameFilePath(path) else { return }
        state.withLock { _ = $0.locate(path) }
    }

    /// Returns `true` if there is a file at a path; otherwise, `false`.
    ///
    /// Unlike reading, this doesn't count an archive as used, and ignores what a pure server allows.
    ///
    /// ```swift
    /// let hasIntro = files.fileExists(at: "video/intro.roq")
    /// ```
    ///
    /// - Parameter path: The file's path.
    /// - Returns: `true` if any place in the search path has the file; otherwise, `false`.
    public func fileExists(at path: String) -> Bool {
        guard let path = GameFilePath(path) else { return false }
        return state.withLock { $0.exists(path) }
    }

    /// Returns `true` if a file was saved for the running game; otherwise, `false` (`FS_FileExists`).
    ///
    /// Use it to find a name for a screenshot or demo that overwrites nothing.
    ///
    /// ```swift
    /// let isTaken = files.savedFileExists(at: "screenshots/shot0001.jpg")
    /// ```
    ///
    /// - Parameter path: The file's path.
    /// - Returns: `true` if saving to `path` would replace a file; otherwise, `false`.
    public func savedFileExists(at path: String) -> Bool {
        guard let path = GameFilePath(path) else { return false }
        return state.withLock { $0.searchPath.savedFolder.url(of: path).isFile }
    }

    /// Returns what id's code would have printed since the last call, and forgets it.
    ///
    /// - Returns: The notices in the order they arose.
    public func takeNotices() -> [ConsoleNotice] { state.withLock { $0.takeNotices() } }

    /// The search path and the open files, as the `path` command lists them (`FS_Path_f`).
    public var searchPathText: String { state.withLock { $0.searchPathText } }
}
