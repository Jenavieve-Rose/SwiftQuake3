// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem

/// What the launcher knows about the player's Quake III data.
enum GameDataFolder: Equatable {
    /// The player has not picked a folder yet.
    case notChosen
    /// The folder was picked, but some of id's archives are not in it.
    case incomplete(folder: URL, missingArchives: [String])
    /// `baseGame` is a `baseq3` directory holding all nine id archives.
    case ready(baseGame: URL)

    /// Classifies a folder the player picked. Both the installation folder (the one that contains
    /// `baseq3`) and `baseq3` itself are accepted, because players reasonably pick either.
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
