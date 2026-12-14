// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Synchronization

/// Saving files, always in the running game's folder inside ``GameFolders/saved``.
extension GameFileSystem {
    /// Saves a whole file, replacing one that is there (`FS_WriteFile`).
    ///
    /// Folders on the way are created. A failure leaves a notice.
    ///
    /// ```swift
    /// files.save(configuration.text.gameBytes, to: "q3config.cfg")
    /// ```
    ///
    /// - Parameters:
    ///   - bytes: The contents.
    ///   - path: The file's path below the running game's folder.
    /// - Returns: `true` if the file was saved; `false` if the path is not allowed or the disk refused.
    @discardableResult
    public func save(_ bytes: [UInt8], to path: String) -> Bool {
        state.withLock { state in
            if let url = state.prepareToSave(at: path), (try? Data(bytes).write(to: url, options: .atomic)) != nil {
                return true
            }
            state.note("Failed to open \(path)\n")
            return false
        }
    }
}

extension FileSystemState {
    /// Returns the location to save a file at, after creating the folders on the way (`FS_CreatePath`).
    ///
    /// This is the only way to a location that is written to. No file or folder on the way from the folder for
    /// saved files may be a link, even one to nowhere, because a link could lead out of it.
    ///
    /// - Parameter text: The file's path below the running game's folder.
    /// - Returns: The location, or `nil`, with a notice when the path tried to climb out.
    mutating func prepareToSave(at text: String) -> URL? {
        let folder = searchPath.savedFolder
        guard let path = GameFilePath(text) else {
            note("WARNING: refusing to create relative path \"\(folder.consolePath)/\(text)\"\n")
            return nil
        }
        let url = folder.url(of: path)
        guard !Self.hasLink(from: folder.root, along: "\(folder.name.diskText)/\(path.relativePath)"), !url.isFolder
        else { return nil }
        let parent = url.deletingLastPathComponent()
        guard (try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)) != nil
        else { return nil }
        return url
    }

    /// Returns `true` if a path passes through a link or ends in one; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - root: The folder the path starts in, which may itself be a link.
    ///   - path: The path, with forward slashes.
    /// - Returns: `true` if any part of the path that exists is a link; otherwise, `false`.
    private static func hasLink(from root: URL, along path: String) -> Bool {
        var location = root
        return path.split(separator: "/").contains { name in
            location.append(path: name)
            return (try? location.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        }
    }
}
