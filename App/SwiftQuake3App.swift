// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI

/// The application's entry point, a single window that shows ``LaunchView``.
///
/// The app owns the ``GameDataSelection`` so that the player's choice outlives the window's views. The
/// window is sized by its content.
@main
struct SwiftQuake3App: App {
    /// The player's choice of game data, created once at launch.
    @State private var dataSelection = GameDataSelection()

    var body: some Scene {
        WindowGroup {
            LaunchView(dataSelection: dataSelection)
        }
        .windowResizability(.contentSize)
    }
}
