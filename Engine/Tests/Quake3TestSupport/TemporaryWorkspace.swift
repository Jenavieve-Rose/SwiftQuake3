// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
public import Quake3FileSystem

/// A throwaway directory tree for one test.
///
/// A test creates one and fills it; every path is relative to ``root``. It is a class so that the tree is
/// removed when the last reference to it goes away.
///
/// ```swift
/// let workspace = try TemporaryWorkspace()
/// try workspace.write("set name player\n", to: "data/baseq3/autoexec.cfg")
/// let baseGame = try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
/// ```
public final class TemporaryWorkspace: Sendable {
    /// The top of the tree, a uniquely named folder in the temporary directory.
    public let root: URL

    /// Creates a workspace with an empty ``root``.
    ///
    /// - Throws: The file system's error when the folder can't be created.
    public init() throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "swiftquake3-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Removes ``root`` and everything in it, ignoring any failure.
    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    /// Creates a directory, with any missing parents, and returns its location.
    ///
    /// ```swift
    /// let saved = try workspace.makeDirectory("home")
    /// ```
    ///
    /// - Parameter relativePath: The directory's path below ``root``.
    /// - Returns: The directory's URL.
    /// - Throws: The file system's error when the directory can't be created.
    @discardableResult
    public func makeDirectory(_ relativePath: String) throws -> URL {
        let directory = root.appending(path: relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes a file, with any missing folders on the way, and returns its location.
    ///
    /// ```swift
    /// let archive = try workspace.write(builder.data, to: "data/baseq3/pak0.pk3")
    /// ```
    ///
    /// - Parameters:
    ///   - contents: The file's contents.
    ///   - relativePath: The file's path below ``root``.
    /// - Returns: The file's URL.
    /// - Throws: The file system's error when the file can't be written.
    @discardableResult
    public func write(_ contents: Data, to relativePath: String) throws -> URL {
        let file = root.appending(path: relativePath)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file)
        return file
    }

    /// Creates a `baseq3` directory that holds small archives, and returns its location.
    ///
    /// The archives are all alike, with one `default.cfg` in each.
    ///
    /// ```swift
    /// try workspace.makeBaseGame(inFolder: "data", archives: ["pak0.pk3"])
    /// ```
    ///
    /// - Parameters:
    ///   - folder: The path below ``root`` of the folder to put `baseq3` in.
    ///   - archives: The file names to create, such as `pak0.pk3`.
    /// - Returns: The `baseq3` directory's URL.
    /// - Throws: The file system's error when a directory or file can't be created.
    @discardableResult
    public func makeBaseGame(inFolder folder: String, archives: [String]) throws -> URL {
        let baseGame = try makeDirectory("\(folder)/\(BaseGame.directoryName)")
        var builder = ZipBuilder()
        builder.add("default.cfg", "unbindall\n")
        for name in archives { try builder.data.write(to: baseGame.appending(path: name)) }
        return baseGame
    }

    /// Links id's nine archives into the workspace, and returns the folders of a game that has only them.
    ///
    /// The player's folder may hold other archives and loose files, which would change what a test finds.
    ///
    /// ```swift
    /// let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
    /// ```
    ///
    /// - Returns: The folders.
    /// - Throws: The file system's error when a link can't be made, and `CocoaError` without retail data.
    public func linkRetailArchives() throws -> GameFolders {
        let baseGame = try makeDirectory("data/\(BaseGame.directoryName)")
        for name in BaseGame.idArchiveNames {
            guard let archive = RetailData.archive(named: name) else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.createSymbolicLink(
                at: baseGame.appending(path: name), withDestinationURL: archive)
        }
        return GameFolders(data: root.appending(path: "data"), saved: root.appending(path: "home"))
    }

    /// Returns the path, size and change date of everything below a folder, to prove that nothing changed.
    ///
    /// ```swift
    /// let before = try TemporaryWorkspace.snapshot(of: dataFolder)
    /// ```
    ///
    /// - Parameter folder: The folder.
    /// - Returns: A line for each file and folder, sorted.
    /// - Throws: The file system's error when something can't be examined.
    public static func snapshot(of folder: URL) throws -> [String] {
        let manager = FileManager.default
        return try manager.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted().map { path in
            let location = folder.appending(path: path).path(percentEncoded: false)
            let attributes = try manager.attributesOfItem(atPath: location)
            let date = attributes[.modificationDate] as? Date
            return "\(path) \(attributes[.size] ?? "") \(date?.timeIntervalSinceReferenceDate ?? 0)"
        }
    }
}
