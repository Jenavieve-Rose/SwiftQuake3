// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// The base game every installation must contain, and the archives id Software shipped for it.
public enum BaseGame {
    /// The folder that holds the base game's archives (`BASEGAME` in `qcommon/qcommon.h`).
    public static let directoryName = "baseq3"

    /// How many archives id Software shipped up to point release 1.32 (`NUM_ID_PAKS`).
    public static let idArchiveCount = 9

    /// `pak0.pk3` through `pak8.pk3`, in mount order.
    public static let idArchiveNames: [String] = (0..<idArchiveCount).map { "pak\($0).pk3" }

    /// The id archives that are absent from `directory`. An empty result means the folder holds a
    /// complete base game by name; checksums are verified when the archives are mounted.
    public static func missingIDArchives(in directory: URL, fileManager: FileManager = .default) -> [String] {
        idArchiveNames.filter { name in
            !fileManager.fileExists(atPath: directory.appending(path: name).path(percentEncoded: false))
        }
    }
}
