// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import SwiftUI
import UniformTypeIdentifiers

/// The first window: says what the app is and gets the player's own game data selected.
/// The game view replaces this once the engine can run a map (design doc, Phase 13).
struct LaunchView: View {
    let dataSelection: GameDataSelection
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

private struct GameDataStatusView: View {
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
