// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import Quake3Assets
import Quake3Audio
import Quake3Client
import Quake3FileSystem
import Quake3Foundation
import Quake3Host
import Quake3MetalRenderer

/// The renderer the main actor made over the game view's layer, on its way to the client's actor.
///
/// The layer must be set up on the main actor, so the surface and the device's renderer are made there; from the
/// moment ``EngineLauncher/start(_:setup:sizeRequest:)`` takes them, only the client's actor and the render actor
/// use them, and the main actor keeps no reference. That handover is what the unchecked conformance rests on.
///
/// ```swift
/// let parts = unsafe EngineParts(renderer: try MetalRenderer(device: device, surface: surface))
/// ```
@unsafe
struct EngineParts: @unsafe @unchecked Sendable {
    /// The device's renderer, drawing into the game view's layer.
    let renderer: MetalRenderer
}

/// Starts the engine on the client's actor and runs it until the player quits or it stops (13.2, D-11).
///
/// The app's ``GameEngine`` calls it once. It makes the scene renderer and the sound system on the client's actor,
/// starts the host with them, and runs the host's frames on the link's ticks. Nothing it makes comes back to the
/// main actor: the app sees the engine only through the link.
enum EngineLauncher {
    /// Makes the renderer and the sound system, starts the host and runs it.
    ///
    /// The renderer and the sound system register their console variables and commands before the client starts,
    /// as `CL_Init`'s `R_Register` and `S_Init` do. The sound plays through PHASE on the audio actor, and the
    /// clipboard is read on the main actor when the console pastes. A failure to start is published on the link for the app to show.
    ///
    /// ```swift
    /// Task { await EngineLauncher.start(parts, setup: setup, sizeRequest: request) }
    /// ```
    ///
    /// - Parameters:
    ///   - parts: The renderer the main actor made.
    ///   - setup: The files, the link, the command line and the translated modules.
    ///   - sizeRequest: Where the window says the size it wants, applied at each `vid_restart`.
    @ClientActor
    static func start(_ parts: EngineParts, setup: HostSetup, sizeRequest: SurfaceSizeRequest) async {
        let link = setup.link
        let files = setup.files
        do throws(EngineError) {
            let scene = try MetalSceneRenderer(
                renderer: unsafe parts.renderer, assets: GameAssets(files: files),
                milliseconds: { Int(link.milliseconds()) })
            scene.sizeRequest = sizeRequest
            // The mouse movement after a frame's events turns its view (r_lateLatch, owner's call, 18 Dec 2026).
            scene.viewLatch = link.viewLatch
            let sound = DirectedSoundSystem(
                read: { path throws(MalformedDataError) in try files.contents(of: path) },
                milliseconds: { link.milliseconds() },
                makeOutput: { mode throws(EngineError) in
                    // At most 250 PHASE updates a second (owner's call, 18 Dec 2026).
                    AudioActorOutput(
                        wrapping: try PHASEAudioOutput(
                            mode: mode, updateInterval: PHASEAudioOutput.cappedUpdateInterval))
                })
            let host = try await GameHost.start(setup, renderer: scene, sound: sound) { client throws(EngineError) in
                try scene.attach(to: client)
                try sound.attach(to: client)
                client.readClipboard = { Self.clipboardText() }
            }
            await host.run()
        } catch {
            link.reportStartFailure(error.message)
        }
    }

    /// Returns the text on the general pasteboard, read on the main actor (`Sys_GetClipboardData`).
    ///
    /// The console asks from the client's actor; the main actor never waits for the client's, so waiting for it
    /// here can't deadlock.
    ///
    /// - Returns: The text, or an empty string when the pasteboard holds none.
    nonisolated static func clipboardText() -> String {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated { NSPasteboard.general.string(forType: .string) ?? "" }
        }
    }
}
