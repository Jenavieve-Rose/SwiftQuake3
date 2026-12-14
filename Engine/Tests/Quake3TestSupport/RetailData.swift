// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
import Quake3FileSystem

/// The retail Quake III Arena data used by tests tagged `.retailData`.
///
/// Set `SWIFTQUAKE3_DATA` to a `baseq3` directory, or keep the data in `Game3/baseq3` (or
/// `Game Files/baseq3`) in a folder above the project. Tests use `RetailData.isAvailable` with
/// `.enabled(if:)` so they skip cleanly, and never pass silently, when the data is absent, then take the
/// folder from ``directory`` or one file from ``archive(named:)``. It has no cases because it is never
/// instantiated.
///
/// ```swift
/// @Test("The player's own base game is complete", .tags(.retailData), .enabled(if: RetailData.isAvailable))
/// func retailBaseGameIsComplete() throws {
///     let directory = try #require(RetailData.directory)
///     #expect(BaseGame.missingIDArchives(in: directory).isEmpty)
/// }
/// ```
public enum RetailData {
    /// The environment variable that overrides the search with the path of a `baseq3` directory.
    public static let environmentKey = "SWIFTQUAKE3_DATA"

    /// The folder names looked for in each folder above the project, in order of preference.
    ///
    /// Each is expected to contain `baseq3`.
    public static let dataFolderNames = ["Game3", "Game Files"]

    /// The `baseq3` directory, or `nil` when no complete copy can be found.
    ///
    /// It is found once, on first use, by searching upward from this source file.
    public static let directory: URL? = locateDirectory(
        environment: ProcessInfo.processInfo.environment,
        searchingUpwardFrom: URL(filePath: #filePath).deletingLastPathComponent()
    )

    /// A Boolean value that indicates whether a complete copy of the data was found.
    public static var isAvailable: Bool { directory != nil }

    /// Returns the location of an archive in the retail data.
    ///
    /// ```swift
    /// let firstArchive = try #require(RetailData.archive(named: "pak0.pk3"))
    /// ```
    ///
    /// - Parameter name: The archive's file name. The file is not checked for; the nine names in
    ///   `BaseGame.idArchiveNames` are sure to exist.
    /// - Returns: The archive's URL, or `nil` when there is no retail data.
    public static func archive(named name: String) -> URL? {
        directory?.appending(path: name)
    }

    /// Returns the nearest `baseq3` directory that holds all nine id archives, the first of them unmodified.
    ///
    /// An override in `environment` wins, and nothing else is tried if it is bad. Otherwise `start` and then
    /// each folder above it, except the root, is checked for one of ``dataFolderNames``.
    ///
    /// ```swift
    /// let found = RetailData.locateDirectory(environment: [:], searchingUpwardFrom: projectFolder)
    /// ```
    ///
    /// - Parameters:
    ///   - environment: The environment variables, of which only ``environmentKey`` is read.
    ///   - start: The folder where the search begins.
    ///   - checksum: The checksum `pak0.pk3` must have, for tests of the search itself.
    ///   - fileManager: The file manager used to look for the archives.
    /// - Returns: The `baseq3` directory, or `nil` when the override is bad or no complete copy is found.
    public static func locateDirectory(
        environment: [String: String],
        searchingUpwardFrom start: URL,
        expecting checksum: UInt32? = BaseGame.idArchiveChecksums.first,
        fileManager: FileManager = .default
    ) -> URL? {
        if let override = environment[environmentKey] {
            let directory = URL(filePath: override, directoryHint: .isDirectory)
            return holdsBaseGame(directory, expecting: checksum, fileManager: fileManager) ? directory : nil
        }
        var ancestor = start.standardizedFileURL
        while ancestor.pathComponents.count > 1 {
            for folderName in dataFolderNames {
                let candidate = ancestor.appending(path: folderName).appending(path: BaseGame.directoryName)
                if holdsBaseGame(candidate, expecting: checksum, fileManager: fileManager) {
                    return candidate
                }
            }
            ancestor.deleteLastPathComponent()
        }
        return nil
    }

    /// Returns `true` if a folder holds all nine id archives and the first is genuine; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - directory: The folder to look in.
    ///   - checksum: The checksum `pak0.pk3` must have.
    ///   - fileManager: The file manager used to look for the archives.
    /// - Returns: `true` if no archive is missing by name and `pak0.pk3` has that checksum; otherwise, `false`.
    private static func holdsBaseGame(
        _ directory: URL, expecting checksum: UInt32?, fileManager: FileManager
    ) -> Bool {
        guard BaseGame.missingIDArchives(in: directory, fileManager: fileManager).isEmpty else { return false }
        let first = try? ZipArchive(at: directory.appending(path: BaseGame.idArchiveNames[0]), name: "pak0.pk3")
        return first != nil && first?.checksum == checksum
    }
}
