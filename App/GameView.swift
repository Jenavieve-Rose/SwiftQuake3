// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Host
import SwiftUI

/// The window's content once the player's data is ready: the game, or why the engine stopped (13.2).
///
/// ``SwiftQuake3App`` shows it instead of ``LaunchView`` when the chosen folder is ready. It owns the
/// ``GameEngine``, puts a ``GameLayerView`` in the window, and covers it with the engine's message if the engine
/// stops with an error.
///
/// ```swift
/// GameView(baseGame: baseGame)
/// ```
struct GameView: View {
    /// The `baseq3` folder of the player's data.
    let baseGame: URL

    /// The engine, made with the view.
    @State private var engine = GameEngine()

    var body: some View {
        ZStack {
            // Under the title bar too, so that in full screen the layer covers the whole display, which direct
            // presentation needs.
            GameLayerRepresentable(engine: engine, baseGame: baseGame)
                .ignoresSafeArea()
            if let message = engine.status.fatalError {
                VStack(spacing: 12) {
                    Label("The engine stopped", systemImage: "exclamationmark.octagon")
                        .font(.title2.bold())
                    Text(message)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                    Button("Quit") { NSApp.terminate(nil) }
                        .keyboardShortcut(.defaultAction)
                }
                .padding(24)
                .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
        .frame(minWidth: 640, minHeight: 480)
        .background(.black)
    }
}

/// The bridge that puts a ``GameLayerView`` in SwiftUI.
///
/// ```swift
/// GameLayerRepresentable(engine: engine, baseGame: baseGame)
/// ```
private struct GameLayerRepresentable: NSViewRepresentable {
    /// The engine the view feeds.
    let engine: GameEngine

    /// The `baseq3` folder of the player's data.
    let baseGame: URL

    /// Makes the game's view.
    ///
    /// - Parameter context: SwiftUI's context, unused.
    /// - Returns: The view.
    func makeNSView(context: Context) -> GameLayerView { GameLayerView(engine: engine, baseGame: baseGame) }

    /// Does nothing: the view's engine and folder never change.
    ///
    /// - Parameters:
    ///   - view: The view.
    ///   - context: SwiftUI's context, unused.
    func updateNSView(_ view: GameLayerView, context: Context) {}
}
