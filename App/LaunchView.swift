// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import SwiftUI
import UniformTypeIdentifiers

/// The first window's content, which says what the app is and gets the player's own game data selected.
///
/// It shows the engine's name and banner, the state of ``dataSelection``, and a button that opens a folder
/// picker and hands the result to ``GameDataSelection/choose(_:)``. The game view replaces this once the
/// engine can run a map (design doc, Phase 13).
///
/// ```swift
/// WindowGroup {
///     LaunchView(dataSelection: dataSelection)
/// }
/// ```
struct LaunchView: View {
    /// The model this view shows and updates, owned by ``SwiftQuake3App``.
    let dataSelection: GameDataSelection

    /// A Boolean value that indicates whether the folder picker is open.
    @State private var isChoosingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(EngineIdentity.productName)
                .font(.largeTitle.bold())
            Text(EngineIdentity.banner)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)

            Divider()

            GameDataStatusView(folder: dataSelection.folder)

            Button("Choose Quake III Arena Folder…") { isChoosingFolder = true }
                .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(width: 520, alignment: .leading)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let chosenFolder) = result {
                dataSelection.choose(chosenFolder)
            }
        }
    }
}

/// A one-line label that tells the player the state of their game data.
///
/// ``LaunchView`` makes one from its selection's folder. Each ``GameDataFolder`` case has its own wording and
/// symbol: a prompt to choose, the list of missing archives, or the path where the data was found.
private struct GameDataStatusView: View {
    /// The state to describe.
    let folder: GameDataFolder

    var body: some View {
        switch folder {
        case .notChosen:
            Label("Choose the folder of your own copy of Quake III Arena.", systemImage: "folder.badge.questionmark")
        case .incomplete(let folder, let missingArchives):
            Label {
                Text("\(folder.lastPathComponent) is missing \(missingArchives.formatted(.list(type: .and))).")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        case .ready(let baseGame):
            Label {
                Text("Game data found in \(baseGame.path(percentEncoded: false)).")
            } icon: {
                Image(systemName: "checkmark.seal")
            }
        }
    }
}
