// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem

/// The state of the Quake III data folder the player picked.
///
/// ``evaluate(_:fileManager:)`` makes every value except ``notChosen`` by looking at the folder on disk.
/// ``GameDataSelection`` holds the current value and the launch window shows it. Only ``ready(baseGame:)``
/// means there is data to play with. Archives are checked by name, not by content.
///
/// ```swift
/// switch GameDataFolder.evaluate(chosenFolder) {
/// case .ready(let baseGame): print("Found \(baseGame.path)")
/// case .incomplete(_, let missingArchives): print("Missing \(missingArchives)")
/// case .notChosen: break
/// }
/// ```
enum GameDataFolder: Equatable {
    /// The state before the player has picked a folder.
    case notChosen

    /// A picked folder that lacks some of id's archives.
    ///
    /// `folder` is the folder exactly as the player picked it. `missingArchives` holds the file names of
    /// the absent archives in mount order, and is never empty when ``evaluate(_:fileManager:)`` made the value.
    case incomplete(folder: URL, missingArchives: [String])

    /// A base game directory that holds all nine id archives.
    ///
    /// `baseGame` is the directory the archives are in: the `baseq3` inside the picked folder, or the picked
    /// folder itself when it has no `baseq3` inside.
    case ready(baseGame: URL)

    /// Returns the state of a folder the player picked.
    ///
    /// Both the installation folder (the one that contains `baseq3`) and `baseq3` itself are accepted,
    /// because players reasonably pick either.
    ///
    /// ```swift
    /// let folder = GameDataFolder.evaluate(URL(filePath: "/Applications/Quake III Arena"))
    /// ```
    ///
    /// - Parameters:
    ///   - chosenFolder: The installation folder or its `baseq3` directory.
    ///   - fileManager: The file manager used to look for the directory and its archives.
    /// - Returns: ``ready(baseGame:)`` if all nine id archives are present; otherwise,
    ///   ``incomplete(folder:missingArchives:)``.
    static func evaluate(_ chosenFolder: URL, fileManager: FileManager = .default) -> GameDataFolder {
        let nestedBaseGame = chosenFolder.appending(path: BaseGame.directoryName, directoryHint: .isDirectory)
        let hasNestedBaseGame = fileManager.fileExists(atPath: nestedBaseGame.path(percentEncoded: false))
        let baseGame = hasNestedBaseGame ? nestedBaseGame : chosenFolder

        let missingArchives = BaseGame.missingIDArchives(in: baseGame, fileManager: fileManager)
        return missingArchives.isEmpty
            ? .ready(baseGame: baseGame)
            : .incomplete(folder: chosenFolder, missingArchives: missingArchives)
    }
}
