// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
import Quake3FileSystem

/// Finds the retail Quake III Arena data used by tests tagged `.retailData`.
///
/// Set `SWIFTQUAKE3_DATA` to a `baseq3` directory, or keep the data in `Game3/baseq3` (or
/// `Game Files/baseq3`) in a folder above the project. Tests use `RetailData.isAvailable` with
/// `.enabled(if:)` so they skip cleanly, and never pass silently, when the data is absent.
public enum RetailData {
    public static let environmentKey = "SWIFTQUAKE3_DATA"

    /// Folder names searched for beside the project, each expected to contain `baseq3`.
    public static let dataFolderNames = ["Game3", "Game Files"]

    /// The `baseq3` directory, or `nil` when no complete copy can be found.
    public static let directory: URL? = locateDirectory(
        environment: ProcessInfo.processInfo.environment,
        searchingUpwardFrom: URL(filePath: #filePath).deletingLastPathComponent()
    )

    public static var isAvailable: Bool { directory != nil }

    /// One of the nine id archives, for example `archive(named: "pak0.pk3")`.
    public static func archive(named name: String) -> URL? {
        directory?.appending(path: name)
    }

    /// Resolves the data directory: the environment override wins; otherwise each ancestor of `start`
    /// is checked for one of `dataFolderNames`. A directory counts only if all nine id archives are in it.
    public static func locateDirectory(
        environment: [String: String],
        searchingUpwardFrom start: URL,
        fileManager: FileManager = .default
    ) -> URL? {
        if let override = environment[environmentKey] {
            let directory = URL(filePath: override, directoryHint: .isDirectory)
            return holdsBaseGame(directory, fileManager: fileManager) ? directory : nil
        }
        var ancestor = start.standardizedFileURL
        while ancestor.pathComponents.count > 1 {
            for folderName in dataFolderNames {
                let candidate = ancestor.appending(path: folderName).appending(path: BaseGame.directoryName)
                if holdsBaseGame(candidate, fileManager: fileManager) {
                    return candidate
                }
            }
            ancestor.deleteLastPathComponent()
        }
        return nil
    }

    private static func holdsBaseGame(_ directory: URL, fileManager: FileManager) -> Bool {
        BaseGame.missingIDArchives(in: directory, fileManager: fileManager).isEmpty
    }
}
