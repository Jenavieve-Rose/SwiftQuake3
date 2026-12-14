// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// The base game every installation must contain, and the archives id Software shipped for it.
///
/// The constants name the folder and its archives as the original does, and
/// ``missingIDArchives(in:fileManager:)`` compares a folder on disk with them. The launcher and the tests use
/// it to tell whether a folder holds the player's Quake III data. It has no cases because it is never
/// instantiated.
///
/// ```swift
/// let baseGame = installation.appending(path: BaseGame.directoryName)
/// let isComplete = BaseGame.missingIDArchives(in: baseGame).isEmpty
/// ```
public enum BaseGame {
    /// The name of the folder that holds the base game's archives (`BASEGAME` in `qcommon/qcommon.h`).
    public static let directoryName = "baseq3"

    /// The number of archives id Software shipped up to point release 1.32 (`NUM_ID_PAKS`).
    public static let idArchiveCount = 9

    /// The archives' file names, `pak0.pk3` through `pak8.pk3`, in mount order.
    public static let idArchiveNames: [String] = (0..<idArchiveCount).map { "pak\($0).pk3" }

    /// Returns the names of the id archives that are absent from `directory`.
    ///
    /// Archives are looked for by name only; their contents are not read.
    ///
    /// ```swift
    /// let missing = BaseGame.missingIDArchives(in: baseGame)
    /// if missing.isEmpty { print("All nine archives are here.") }
    /// ```
    ///
    /// - Parameters:
    ///   - directory: The folder to look in, normally a `baseq3` directory.
    ///   - fileManager: The file manager used to look for each archive.
    /// - Returns: The missing file names in mount order; empty when all nine are present.
    public static func missingIDArchives(in directory: URL, fileManager: FileManager = .default) -> [String] {
        idArchiveNames.filter { name in
            !fileManager.fileExists(atPath: directory.appending(path: name).path(percentEncoded: false))
        }
    }
}
