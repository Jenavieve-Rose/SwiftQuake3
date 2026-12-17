// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import GameController
import Quake3Commands
import Quake3Host
import Quake3MetalRenderer
import QuartzCore
import Synchronization

/// The AppKit view the game draws into: a Metal layer, the display link that ticks the engine, and the keyboard
/// and mouse turned into the engine's events (13.2, 13.3).
///
/// ``GameView`` makes one inside the SwiftUI window. It starts the engine once it is in a window and its layer has
/// a size, then on every display refresh calls ``GameEngine/step()``, or 20 times a second from a timer while the
/// display link is quiet. Keys go through ``MacKeyboard``; typed text
/// goes as characters; the mouse's raw moves come from `GCMouse` while the engine has the pointer, or from the
/// view's own events on a Mac without one. When the window stops being key, every held key is let go. A change of
/// size, such as entering full screen, asks the engine for a `vid_restart` at the new size, as id's mode changes
/// did.
///
/// At launch the app comes to the front, and the engine's frames are held until the window is in the mode the
/// configuration asks for, so a game set to full screen draws its first frame there. The frames are held again
/// whenever the window goes in or out of full screen.
///
/// ```swift
/// let view = GameLayerView(engine: engine, baseGame: baseGame)
/// ```
final class GameLayerView: NSView {
    /// The engine this view feeds.
    let engine: GameEngine

    /// The `baseq3` folder of the player's data.
    private let baseGame: URL

    /// The display link that ticks the engine, while the view is in a window.
    private var displayLink: CADisplayLink?

    /// The timer that ticks the engine while the display link is quiet: the window is hidden, or the display
    /// sleeps.
    private var fallbackTimer: Timer?

    /// The time of the display link's last tick, in seconds of `CACurrentMediaTime()`.
    private var lastRefresh = 0.0

    /// The size in pixels the engine was last told, so a resize asks for one restart.
    private var appliedSize: PixelSize?

    /// The last value of ``HostStatus/wantsFullScreen`` the window was made to follow, or `nil` before the first.
    private var followedFullScreen: Bool?

    /// The observers of the window's focus, removed when the view leaves it.
    private var observers: [any NSObjectProtocol] = []

    /// A Boolean value that indicates whether `GCMouse` gives the pointer's raw moves.
    var hasRawMouse = false

    /// Creates the view for an engine and a data folder.
    ///
    /// - Parameters:
    ///   - engine: The engine to start and feed.
    ///   - baseGame: The `baseq3` folder of the player's data.
    init(engine: GameEngine, baseGame: URL) {
        self.engine = engine
        self.baseGame = baseGame
        super.init(frame: NSRect(x: 0, y: 0, width: 1024, height: 768))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    /// Not available: the view is made in code.
    ///
    /// - Parameter coder: Unused.
    required init?(coder: NSCoder) { nil }

    /// The view's layer: a Metal layer, which the renderer draws into.
    ///
    /// - Returns: A new `CAMetalLayer`.
    override func makeBackingLayer() -> CALayer { CAMetalLayer() }

    /// The view takes key events.
    override var acceptsFirstResponder: Bool { true }

    /// The view's size in pixels.
    private var pixelSize: PixelSize {
        let size = convertToBacking(bounds).size
        return PixelSize(width: Int(size.width), height: Int(size.height))
    }

    /// Starts the engine and the display link when the view is put in a window, and stops the link when it leaves.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopTicking()
        // NSView's window is an unowned reference; AppKit clears it before the window goes.
        guard let window = unsafe window, let layer = layer as? CAMetalLayer else { return }
        // Asks for the focus; macOS gives it only if the app in front lets it go, so a copy started from a shell
        // stays behind until the player clicks it (followFullScreenRequest waits for that).
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(self)
        window.acceptsMouseMovedEvents = true
        layer.contentsScale = window.backingScaleFactor
        // An opaque layer that fills a full-screen window can go to the display directly, with no compositing.
        layer.isOpaque = true
        let size = pixelSize
        appliedSize = size
        if followedFullScreen == nil { engine.link.holdFrames(true) }
        engine.start(baseGame: baseGame, layer: layer, pixelSize: size)
        engine.isWindowKey = window.isKeyWindow
        let center = NotificationCenter.default
        for (name, isKey) in [(NSWindow.didBecomeKeyNotification, true), (NSWindow.didResignKeyNotification, false)] {
            observers.append(
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.engine.isWindowKey = isKey }
                })
        }
        observeFullScreenChanges(of: window)
        let link = displayLink(target: self, selector: #selector(refresh))
        link.add(to: .main, forMode: .common)
        displayLink = link
        let timer = Timer(timeInterval: Self.fallbackInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickIfDisplayLinkIsQuiet() }
        }
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
        attachRawMouse()
    }

    /// Holds the engine's frames while the window goes in or out of full screen, and sizes the engine once it has.
    ///
    /// - Parameter window: The view's window.
    private func observeFullScreenChanges(of window: NSWindow) {
        let center = NotificationCenter.default
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
            observers.append(
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.holdFramesForTransition() }
                })
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            observers.append(
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.applySizeIfChanged()
                        self?.engine.link.holdFrames(false)
                    }
                })
        }
    }

    /// Holds the engine's frames while the window changes mode, and lets them go after ``transitionHoldLimit``
    /// at the latest.
    ///
    /// AppKit reports a change that failed only to the window's delegate, which SwiftUI owns, so a time limit
    /// stands in for that report.
    private func holdFramesForTransition() {
        let link = engine.link
        link.holdFrames(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.transitionHoldLimit) { link.holdFrames(false) }
    }

    /// The longest the engine's frames wait for the window to change mode, in seconds; AppKit's animation takes
    /// under one.
    private static let transitionHoldLimit = 3.0

    /// The fallback timer's period in seconds: 20 frames a second, the server's own rate.
    private static let fallbackInterval = 0.05

    /// Ticks the engine on a display refresh.
    ///
    /// - Parameter link: The display link.
    @objc private func refresh(_ link: CADisplayLink) {
        lastRefresh = CACurrentMediaTime()
        step()
    }

    /// Ticks the engine when the display link has missed two of the timer's periods.
    ///
    /// The display link stops while the window is hidden or the display sleeps, but the engine must go on: a
    /// local server's clients and time keep moving, as id's `Com_Frame` kept running when its window wasn't
    /// drawn.
    private func tickIfDisplayLinkIsQuiet() {
        if CACurrentMediaTime() - lastRefresh > 2 * Self.fallbackInterval { step() }
    }

    /// Ticks the engine, and stops ticking once the engine has stopped with an error.
    ///
    /// Before each tick the engine learns whether the window has the keyboard and where the view's centre is on
    /// screen, so it captures the pointer only while the game has focus, and holds it inside the window. Reading the
    /// window each tick doesn't depend on a focus notification that came before the view was listening.
    private func step() {
        if let window = unsafe window {
            let isKey = window.isKeyWindow && NSApp.isActive
            if engine.isWindowKey != isKey { engine.isWindowKey = isKey }
            let centre = NSPoint(x: bounds.midX, y: bounds.midY)
            engine.pointerHome = Self.displayPoint(of: centre, in: self, window: window)
        }
        engine.step()
        if engine.status.fatalError != nil { stopTicking() }
        followFullScreenRequest()
        followDisplaySync()
    }

    /// Makes the layer wait for the display's refresh, or not, as the game's `r_swapInterval` says, and keeps
    /// two drawables while it waits.
    ///
    /// With display sync off a drawable is shown as soon as it is presented, so the frame rate isn't held to the
    /// display's, and a frame can tear, as a swap interval of 0 allowed in id's OpenGL. macOS then sends a
    /// full-screen game straight to the display.
    ///
    /// With display sync on, macOS composites the layer, and a frame drawn each refresh waits behind the others
    /// in the layer's queue: with the default three drawables the Metal HUD showed 22 to 30 ms from present to
    /// screen at 120 Hz. Two drawables take one refresh out of that (about 15 ms), at the cost of a stall instead
    /// of a queued frame when one takes longer than a refresh. Without sync the layer keeps three, so a frame
    /// never waits for a drawable while the last two are on their way to the screen.
    private func followDisplaySync() {
        guard engine.status.isStarted, let layer = layer as? CAMetalLayer else { return }
        let isSynchronized = engine.status.isSynchronizedToDisplay
        if layer.displaySyncEnabled != isSynchronized { layer.displaySyncEnabled = isSynchronized }
        let drawables = isSynchronized ? 2 : 3
        if layer.maximumDrawableCount != drawables { layer.maximumDrawableCount = drawables }
    }

    /// Puts the window in or out of full screen when the game's `r_fullscreen` changes, and once when the engine
    /// has started, before its first frame.
    ///
    /// Only a change of the variable moves the window, so a window the player put in or out of full screen with
    /// the green button or Control-Command-F stays as they left it until the next change. The first time, the
    /// engine's frames, held since it started, go on once the window is in full screen, or at once when it needs no
    /// change.
    ///
    /// A copy started in the background, from a shell, waits with its frames held until the player brings it to
    /// the front: macOS lets no app take the focus for itself, and a window that isn't in front goes to full
    /// screen only once it is, so it would otherwise start its game in a window.
    private func followFullScreenRequest() {
        guard engine.status.isStarted, let window = unsafe window else { return }
        let isWanted = engine.status.wantsFullScreen
        guard isWanted != followedFullScreen else { return }
        let isFirst = followedFullScreen == nil
        let needsChange = window.styleMask.contains(.fullScreen) != isWanted
        if isFirst, needsChange, !(NSApp.isActive && window.isKeyWindow) { return }
        followedFullScreen = isWanted
        if needsChange { window.toggleFullScreen(nil) }
        guard isFirst else { return }
        if needsChange { holdFramesForTransition() } else { engine.link.holdFrames(false) }
    }

    /// Returns a point of a view in the global display coordinates `CGWarpMouseCursorPosition` takes: from the top
    /// left of the main display, down positive.
    ///
    /// - Parameters:
    ///   - point: The point in the view's coordinates.
    ///   - view: The view.
    ///   - window: The view's window.
    /// - Returns: The point on the displays.
    private static func displayPoint(of point: NSPoint, in view: NSView, window: NSWindow) -> CGPoint {
        let onScreen = window.convertPoint(toScreen: view.convert(point, to: nil))
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: onScreen.x, y: mainHeight - onScreen.y)
    }

    /// Stops the display link and the fallback timer.
    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    /// Asks the engine to restart its video at the view's new size, once a live resize ends.
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        applySizeIfChanged()
    }

    /// Asks for a restart at the new size when the view's size changes outside a live resize.
    ///
    /// - Parameter newSize: The new size, in points.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !inLiveResize { applySizeIfChanged() }
    }

    /// Tells the renderer the view's size in pixels and asks for a `vid_restart` when it changed.
    private func applySizeIfChanged() {
        let size = pixelSize
        guard engine.isStarted, size != appliedSize else { return }
        appliedSize = size
        engine.sizeRequest.size.withLock { $0 = size }
        engine.post(.consoleLine("vid_restart"))
    }

    /// Takes the mouse's raw moves from `GCMouse` when there is one, now and whenever one connects.
    private func attachRawMouse() {
        let connect: @MainActor (GCMouse?) -> Void = { [weak self] mouse in
            guard let self, let input = mouse?.mouseInput else { return }
            hasRawMouse = true
            input.mouseMovedHandler = { [weak self] _, horizontal, vertical in
                MainActor.assumeIsolated {
                    self?.engine.movePointer(horizontal: Double(horizontal), vertical: -Double(vertical))
                }
            }
        }
        connect(GCMouse.current)
        observers.append(
            NotificationCenter.default.addObserver(forName: .GCMouseDidBecomeCurrent, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { connect(GCMouse.current) }
            })
    }
}
