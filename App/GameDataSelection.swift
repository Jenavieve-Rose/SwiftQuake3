// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Observation

/// The launcher's model of which data folder the player picked, remembered between launches.
///
/// ``SwiftQuake3App`` creates one and passes it to ``LaunchView``, which shows ``folder`` and calls
/// ``choose(_:)`` when the player picks a folder. Only the folder's URL is saved; its contents are checked
/// again at each launch, so archives added or removed in between are noticed.
///
/// ```swift
/// let selection = GameDataSelection()
/// selection.choose(chosenFolder)
/// if case .ready(let baseGame) = selection.folder { print(baseGame.path) }
/// ```
@MainActor
@Observable
final class GameDataSelection {
    /// The state of the remembered folder, or ``GameDataFolder/notChosen`` when there is none.
    ///
    /// It is worked out at launch and on each ``choose(_:)``, not when files in the folder change.
    private(set) var folder: GameDataFolder

    /// The store that keeps the chosen folder between launches.
    private let defaults: UserDefaults
    /// The key in `defaults` under which the chosen folder's URL is saved.
    private static let chosenFolderKey = "chosenGameDataFolder"

    /// Creates a selection from the folder remembered in `defaults`, if there is one.
    ///
    /// - Parameter defaults: The store to read the remembered folder from and save later choices to. Tests
    ///   pass a suite of their own.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folder = defaults.url(forKey: Self.chosenFolderKey).map { GameDataFolder.evaluate($0) } ?? .notChosen
    }

    /// Remembers a folder the player picked and updates ``folder`` to its state.
    ///
    /// An incomplete folder is remembered too, so the player can add the missing archives and relaunch.
    ///
    /// ```swift
    /// selection.choose(URL(filePath: "/Applications/Quake III Arena"))
    /// ```
    ///
    /// - Parameter chosenFolder: The installation folder or its `baseq3` directory.
    func choose(_ chosenFolder: URL) {
        defaults.set(chosenFolder, forKey: Self.chosenFolderKey)
        folder = GameDataFolder.evaluate(chosenFolder)
    }
}
