// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import SwiftUI

/// The application's entry point, a single window that shows the game, or ``LaunchView`` until the player's data
/// is ready.
///
/// The app owns the ``GameDataSelection`` so that the player's choice outlives the window's views. With a
/// complete data folder the window shows ``GameView``, which starts the engine and the intro; otherwise it shows
/// the launcher to pick one. The window opens at 1280 × 960 points, twice id's default 640 × 480, and can be resized;
/// with `r_fullscreen` 1, id's default, the game puts it in full screen once it starts (``GameLayerView``). The game
/// restarts its video at each new size.
@main
struct SwiftQuake3App: App {
    /// The player's choice of game data, created once at launch.
    @State private var dataSelection = GameDataSelection()

    var body: some Scene {
        Window(EngineIdentity.productName, id: "game") {
            switch dataSelection.folder {
            case .ready(let baseGame): GameView(baseGame: baseGame)
            case .notChosen, .incomplete: LaunchView(dataSelection: dataSelection)
            }
        }
        .defaultSize(width: 1280, height: 960)
        .windowResizability(.contentMinSize)
    }
}
