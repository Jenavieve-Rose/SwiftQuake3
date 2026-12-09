// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI

@main
struct SwiftQuake3App: App {
    @State private var dataSelection = GameDataSelection()

    var body: some Scene {
        WindowGroup {
            LaunchView(dataSelection: dataSelection)
        }
        .windowResizability(.contentSize)
    }
}
