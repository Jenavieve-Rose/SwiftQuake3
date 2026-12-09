// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Observation

/// The launcher's model: which data folder the player picked, remembered between launches.
@MainActor
@Observable
final class GameDataSelection {
    private(set) var folder: GameDataFolder

    private let defaults: UserDefaults
    private static let chosenFolderKey = "chosenGameDataFolder"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folder = defaults.url(forKey: Self.chosenFolderKey).map { GameDataFolder.evaluate($0) } ?? .notChosen
    }

    func choose(_ chosenFolder: URL) {
        defaults.set(chosenFolder, forKey: Self.chosenFolderKey)
        folder = GameDataFolder.evaluate(chosenFolder)
    }
}
