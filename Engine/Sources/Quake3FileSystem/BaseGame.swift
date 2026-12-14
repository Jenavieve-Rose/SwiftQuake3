// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
import Quake3Foundation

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

    /// The checksum of each id archive in mount order, as ``ZipArchive/checksum`` computes it.
    ///
    /// They are what id's own `FS_LoadZipFile` (`qcommon/files.c`) gives for the retail files. An archive with
    /// another checksum is not the one id shipped.
    public static let idArchiveChecksums: [UInt32] = [
        1_566_731_103, 298_122_907, 412_165_236, 2_991_495_316, 1_197_932_710, 4_087_071_573, 3_709_064_859,
        908_855_077, 977_125_798,
    ]

    /// Returns `true` if a server's archive is one that id shipped; otherwise, `false` (`FS_idPak`).
    ///
    /// A client never downloads these, whatever a server offers.
    ///
    /// ```swift
    /// BaseGame.isIDArchive("baseq3/pak0", ofGame: "baseq3")  // true
    /// ```
    ///
    /// - Parameters:
    ///   - path: The game folder and the archive's name without its extension, in any case.
    ///   - game: The game folder to check for, such as `baseq3` or `missionpack`.
    /// - Returns: `true` for `pak0` to `pak8` in that folder; otherwise, `false`.
    public static func isIDArchive(_ path: String, ofGame game: String) -> Bool {
        (0..<idArchiveCount).contains { GamePath.compare(path, "\(game)/pak\($0)") == .orderedSame }
    }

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
