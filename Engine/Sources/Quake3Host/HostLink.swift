// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import Synchronization

/// The one channel between the app's main actor and the host: input and ticks in, the host's status out.
///
/// The app makes one, gives it to ``GameHost``, and keeps it. AppKit's handlers post ``SystemEvent`` values
/// with ``post(_:)`` and the display link calls ``tick()``; the host takes the events at the start of each of its
/// event loops, in the order they were posted, and runs a frame when a tick wakes it. The host writes its
/// ``HostStatus`` after each frame and the app reads it on the next tick, so the main actor never touches game state
/// (design doc 6.1, audit A13.1).
///
/// ```swift
/// let link = HostLink()
/// link.post(SystemEvent(time: link.milliseconds(), kind: .key(.escape, isDown: true)))
/// link.tick()
/// if link.status.capturesPointer { hidePointer() }
/// ```
public final class HostLink: Sendable {
    /// The events posted and not yet taken.
    private let inbox = Mutex<[SystemEvent]>([])

    /// The status the host published last.
    private let published = Mutex(HostStatus())

    /// The stream of ticks, which ``ticks`` hands to the host.
    private let tickStream: AsyncStream<Void>

    /// The end of ``tickStream`` that ``tick()`` writes to.
    private let tickContinuation: AsyncStream<Void>.Continuation

    /// Whether ``finish()`` was called, for a host that runs frames without waiting for ticks.
    private let finished = Mutex(false)

    /// Whether the app has asked the host to hold its frames, which ``holdFrames(_:)`` sets.
    private let framesHeld = Mutex(false)

    /// The moment the link was made, from which ``milliseconds()`` counts.
    private let start = ContinuousClock.now

    /// The pointer movement frames haven't seen yet, which the renderer turns the view by (`r_lateLatch`).
    ///
    /// Every mouse movement posted is counted in it, and every ``takeEvents()`` marks what has been taken; the
    /// app gives the same latch to the scene renderer, and the host to the client.
    public let viewLatch = ViewLatch()

    /// A clock that replaces the real one, or `nil` for the real clock.
    private let clock: (@Sendable () -> Int32)?

    /// Creates a link with no events and the status of a host that hasn't started.
    ///
    /// - Parameter clock: A clock in milliseconds to use instead of the real one, so that tests repeat: the
    ///   game's random seed and the modules' `Milliseconds` calls read it. `nil` uses the real clock.
    public init(clock: (@Sendable () -> Int32)? = nil) {
        self.clock = clock
        // A tick that comes while the host is busy replaces any waiting one: frames are never queued up.
        (tickStream, tickContinuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Returns the milliseconds since the link was made, the engine's clock (`Sys_Milliseconds`), or the clock the
    /// link was made with.
    ///
    /// - Returns: The time, which wraps after about 24 days as id's did.
    public func milliseconds() -> Int32 {
        if let clock { return clock() }
        let elapsed = ContinuousClock.now - start
        let milliseconds = elapsed.components.seconds &* 1000 &+ elapsed.components.attoseconds / 1_000_000_000_000_000
        return Int32(truncatingIfNeeded: milliseconds)
    }

    /// Posts an event for the host (`Sys_QueEvent`).
    ///
    /// A mouse movement is also counted in ``viewLatch``.
    ///
    /// - Parameter event: The event, stamped with ``milliseconds()``.
    public func post(_ event: SystemEvent) {
        inbox.withLock { inbox in
            inbox.append(event)
            if case .mouseMoved(let horizontal, let vertical) = event.kind {
                viewLatch.addPointer(horizontal: horizontal, vertical: vertical)
            }
        }
    }

    /// Takes every event posted so far, oldest first, and marks their mouse movement taken in ``viewLatch``.
    ///
    /// - Returns: The events.
    func takeEvents() -> [SystemEvent] {
        inbox.withLock { events in
            viewLatch.markTaken()
            defer { events = [] }
            return events
        }
    }

    /// Wakes the host for a frame.
    public func tick() { tickContinuation.yield() }

    /// Ends the stream of ticks, which stops the host's run loop once its frame ends.
    public func finish() {
        finished.withLock { $0 = true }
        tickContinuation.finish()
    }

    /// A Boolean value that indicates whether ``finish()`` was called, so the host's run loop should end.
    public var isFinished: Bool { finished.withLock { $0 } }

    /// Holds the host's frames, or lets them go on.
    ///
    /// The app holds them while its window goes in or out of full screen, so that no frame is drawn at the size
    /// the window is leaving and the game starts at the size it ends at. While they are held the host waits for
    /// ticks and runs nothing; the engine's clock goes on, so the next frame takes the time that passed.
    ///
    /// ```swift
    /// link.holdFrames(true)   // NSWindow.willEnterFullScreenNotification
    /// link.holdFrames(false)  // NSWindow.didEnterFullScreenNotification
    /// ```
    ///
    /// - Parameter isHeld: `true` to hold the frames; `false` to run them again.
    public func holdFrames(_ isHeld: Bool) { framesHeld.withLock { $0 = isHeld } }

    /// A Boolean value that indicates whether the app holds the host's frames (``holdFrames(_:)``).
    public var areFramesHeld: Bool { framesHeld.withLock { $0 } }

    /// The ticks, for the host's run loop.
    var ticks: AsyncStream<Void> { tickStream }

    /// The status the host published last.
    public var status: HostStatus { published.withLock { $0 } }

    /// Publishes the host's status.
    ///
    /// - Parameter status: The new status.
    func publish(_ status: HostStatus) { published.withLock { $0 = status } }

    /// Publishes that the engine couldn't start, for the app to show.
    ///
    /// The host never ran, so nothing else will publish; the app stops ticking when it reads the error.
    ///
    /// ```swift
    /// do { host = try await GameHost.start(setup, renderer: scene, sound: sound) }
    /// catch { link.reportStartFailure(error.message) }
    /// ```
    ///
    /// - Parameter message: What went wrong.
    public func reportStartFailure(_ message: String) {
        published.withLock { $0.fatalError = message }
    }
}

/// What the app needs to know of the host after a frame, and nothing more.
///
/// The host publishes one through ``HostLink`` after every frame. The app reads it to decide whether the pointer is
/// captured, whether to quit, and what to say when the engine stopped.
///
/// ```swift
/// let status = link.status
/// if status.isQuitRequested, status.isStopped { NSApp.terminate(nil) }
/// ```
public struct HostStatus: Equatable, Sendable {
    /// A Boolean value that indicates whether the game wants the pointer captured: always but while the console is
    /// open (`IN_Frame`).
    ///
    /// The menus draw their own cursor and move it by the mouse's deltas, so they need the pointer as play does. id
    /// let the mouse go with the console open only when windowed; the port always does, so the console can be left
    /// for another app.
    public var capturesPointer = false

    /// A Boolean value that indicates whether the player asked to quit (`quit`).
    ///
    /// The engine then shuts its server and client down; the app waits for ``isStopped`` before it ends.
    public var isQuitRequested = false

    /// A Boolean value that indicates whether the host's run loop ended: the player quit and the engine shut
    /// down, a fatal error stopped it, or the ticks ended.
    public var isStopped = false

    /// The message of the fatal error that stopped the engine, or `nil` while it runs.
    public var fatalError: String?

    /// The number of frames the host has run.
    public var frameCount = 0

    /// A Boolean value that indicates whether the game wants the whole screen (`r_fullscreen`, `GLimp_Init`).
    ///
    /// The value is the variable's own, which changes only at a `vid_restart` because the variable is latched, so
    /// the app changes the window when this does, as id's video set-up did, and leaves alone a window the player
    /// put in or out of full screen themselves.
    public var wantsFullScreen = false

    /// A Boolean value that indicates whether frames wait for the display's refresh (`r_swapInterval` not 0).
    ///
    /// The app sets its layer's display sync from it. With it off the host runs frames without waiting for the
    /// display link's ticks, as fast as `com_maxfps` lets it (owner's call, 17 December 2026).
    public var isSynchronizedToDisplay = false

    /// A Boolean value that indicates whether the host has started: it has read the configuration and queued the
    /// command line, and its status says what the configuration asked for, before its first frame.
    public var isStarted = false

    /// Creates the status of a host that hasn't started.
    public init() {}
}
