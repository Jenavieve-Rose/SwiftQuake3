// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import GameController
import Observation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Host
import Quake3MetalRenderer
import QuartzCore
import Synchronization
import TranslatedVM

/// The app's side of the running engine: it starts it, ticks it, passes the player's input on and reads back what
/// the engine publishes (13.2, 13.3).
///
/// ``GameView`` makes one when the player's data is ready and its layer exists. Everything here runs on the main
/// actor, and none of it reads game state: the engine runs on its own actors, and the only things that cross are
/// events going in through the ``HostLink`` and the ``HostStatus`` coming out (audit A13.1, A13.3). The status says
/// whether the pointer is the game's, whether the player quit, and why the engine stopped.
///
/// ```swift
/// let engine = GameEngine()
/// engine.start(baseGame: baseGame, layer: metalLayer, pixelSize: size)
/// engine.post(.key(.escape, isDown: true))
/// ```
@MainActor
@Observable
final class GameEngine {
    /// The link to the engine, made before the engine starts.
    let link = HostLink()

    /// The status the engine published last.
    private(set) var status = HostStatus()

    /// A Boolean value that indicates whether the engine was started.
    private(set) var isStarted = false

    /// The size the renderer draws at, which the next `vid_restart` applies.
    @ObservationIgnored let sizeRequest = SurfaceSizeRequest()

    /// The keys and buttons down now, let go when the window loses focus.
    @ObservationIgnored private var held = HeldKeys()

    /// A Boolean value that indicates whether the pointer is captured: hidden, held still, and its moves sent to
    /// the game.
    @ObservationIgnored private(set) var isPointerCaptured = false

    /// A Boolean value that indicates whether the game's window is the key window.
    @ObservationIgnored var isWindowKey = false {
        didSet { if !isWindowKey { releaseEverything() } }
    }

    /// The centre of the game's view in global display coordinates, where a captured pointer is held; `nil` before
    /// the view is in a window.
    @ObservationIgnored var pointerHome: CGPoint?

    /// The part of the pointer's movement smaller than a count, kept for the next move.
    @ObservationIgnored private var pointerRemainder = SIMD2<Double>.zero

    /// Creates the app's side of an engine that hasn't started.
    init() {}

    /// Starts the engine on a data folder, drawing into a layer.
    ///
    /// The command line is the app's arguments from the first that starts with `+`, as id's was. The saved
    /// folder is the app's own in Application Support. A failure is shown through ``status``.
    ///
    /// - Parameters:
    ///   - baseGame: The `baseq3` folder of the player's data.
    ///   - layer: The game view's layer.
    ///   - pixelSize: The layer's size in pixels.
    func start(baseGame: URL, layer: CAMetalLayer, pixelSize: PixelSize) {
        guard !isStarted else { return }
        isStarted = true
        sizeRequest.size.withLock { $0 = pixelSize }
        do {
            let folders = GameFolders(
                data: baseGame.deletingLastPathComponent(), saved: GameFolders.defaultSavedFolder)
            let files = try GameFileSystem(folders: folders)
            let device = try MetalRenderer.makeDevice()
            let surface = LayerSurface(layer: layer, device: device, size: pixelSize)
            let parts = unsafe EngineParts(renderer: try MetalRenderer(device: device, surface: surface))
            let setup = HostSetup(
                files: files, link: link, commandLine: Self.commandLine(ProcessInfo.processInfo.arguments),
                translations: TranslatedModules.all, checksumFeed: { Int32.random(in: .min ... .max) })
            let sizeRequest = sizeRequest
            Task { await unsafe EngineLauncher.start(parts, setup: setup, sizeRequest: sizeRequest) }
        } catch {
            link.reportStartFailure("\(error)")
            status = link.status
        }
    }

    /// Returns the engine's command line from the app's arguments: everything from the first that starts with `+`.
    ///
    /// ```swift
    /// GameEngine.commandLine(["SwiftQuake3", "-NSDocumentRevisionsDebugMode", "YES", "+map", "q3dm1"])
    /// // "+map q3dm1"
    /// ```
    ///
    /// - Parameter arguments: The process's arguments, its own path first.
    /// - Returns: The command line, or an empty string.
    nonisolated static func commandLine(_ arguments: [String]) -> String {
        guard let first = arguments.firstIndex(where: { $0.hasPrefix("+") }) else { return "" }
        return arguments[first...].joined(separator: " ")
    }

    /// Wakes the engine for a frame and reads what it published after the last one; the display link calls it.
    ///
    /// The pointer is captured while the engine asks for it and the window is key; a quit ends the app once the
    /// engine has shut down.
    func step() {
        link.tick()
        let latest = link.status
        if latest != status { status = latest }
        setPointerCaptured(status.capturesPointer && isWindowKey && status.fatalError == nil)
        if status.isQuitRequested, status.isStopped { NSApp.terminate(nil) }
    }

    /// Posts an event to the engine, stamped with the engine's clock, and keeps track of held keys.
    ///
    /// - Parameter kind: The event.
    func post(_ kind: SystemEvent.Kind) {
        if case .key(let key, let isDown) = kind {
            if !isDown, !held.isDown(key) { return }
            held.record(key, isDown: isDown)
        }
        link.post(SystemEvent(time: link.milliseconds(), kind: kind))
    }

    /// Sends a move of the pointer, in points, while the pointer is captured.
    ///
    /// Fractions of a count are kept for the next move, so slow moves aren't lost. Down is positive, as id's mouse
    /// deltas were.
    ///
    /// - Parameters:
    ///   - horizontal: The move to the right.
    ///   - vertical: The move down.
    func movePointer(horizontal: Double, vertical: Double) {
        guard isPointerCaptured else { return }
        pointerRemainder += SIMD2(horizontal, vertical)
        let whole = pointerRemainder.rounded(.towardZero)
        pointerRemainder -= whole
        guard whole != .zero else { return }
        post(.mouseMoved(horizontal: Int32(whole.x), vertical: Int32(whole.y)))
    }

    /// Lets every held key and button go and frees the pointer: the window lost focus, so AppKit sends no more
    /// releases for them (T13.3).
    func releaseEverything() {
        for key in held.releaseAll() {
            link.post(SystemEvent(time: link.milliseconds(), kind: .key(key, isDown: false)))
        }
        setPointerCaptured(false)
    }

    /// Captures or frees the pointer: moved to ``pointerHome``, hidden and held still while captured, with its moves
    /// going to the game.
    ///
    /// - Parameter isCaptured: Whether the pointer should be captured.
    private func setPointerCaptured(_ isCaptured: Bool) {
        guard isCaptured != isPointerCaptured else { return }
        isPointerCaptured = isCaptured
        pointerRemainder = .zero
        if isCaptured {
            // As id's macosx_input.m did, the cursor goes to the window's centre before it is held, so clicks
            // can't land outside the game.
            if let pointerHome { CGWarpMouseCursorPosition(pointerHome) }
            NSCursor.hide()
            CGAssociateMouseAndMouseCursorPosition(0)
        } else {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
        }
    }
}
