// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Client
import Quake3Commands
public import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3Server
import Quake3VM

/// The engine's host: start-up, the frame, and recovery from errors (`Com_Init`, `Com_Frame` and `Com_Error`,
/// `common.c`).
///
/// The host lives on ``ClientActor`` with the client it owns, because the console's command buffer is the client's.
/// The server lives on ``ServerActor`` inside a ``ServerHost``; the two exchange packets only through the loopback
/// and hand the console variables back and forth with each piece of server work, so neither ever reads the other's
/// state (design decision D-11). Each frame keeps 1.32b's order: system events and loopback packets, the command
/// buffer, the server's frame, events and packets again, the command buffer, the client's frame.
///
/// The app makes the host on the client actor with ``start(_:)`` and calls ``run()``, which runs a frame on each of
/// ``HostLink``'s ticks; tests call ``runFrame(at:)`` with times of their own.
///
/// ```swift
/// let host = try await GameHost.start(setup)
/// try await host.run()
/// ```
@ClientActor
public final class GameHost {
    /// The client, which owns the console and the command buffer.
    public let client: GameClient

    /// The server, on its own actor.
    public let server: ServerHost

    /// The game's files, shared by the client and the server.
    public let files: GameFileSystem

    /// The channel to the app.
    public let link: HostLink

    /// The packets between the server and the client.
    let loopback: LoopbackTransport

    /// The events taken from the link and not yet handled.
    var events = EventQueue()

    /// The clock that decides when a frame starts.
    var clock = HostClock()

    /// The rule that turns a burst of errors into a fatal one.
    var escalation = ErrorEscalation()

    /// The time of the frame being run, in milliseconds (`com_frameTime`).
    public internal(set) var frameTime: Int32 = 0

    /// The number of frames run (`com_frameNumber`).
    public internal(set) var frameCount = 0

    /// A Boolean value that indicates whether the local server ran a level after the last piece of work on it.
    public internal(set) var isServerRunning = false

    /// A Boolean value that indicates whether the player asked to quit.
    public internal(set) var isQuitRequested = false

    /// The message of the fatal error that stopped the engine, or `nil` while it runs.
    public internal(set) var fatalError: String?

    /// The steps of each frame in the order they ran, kept while ``isRecordingStages`` is set (test T13.1).
    public internal(set) var stages: [HostStage] = []

    /// A Boolean value that indicates whether ``stages`` records the frame's steps.
    public var isRecordingStages = false

    /// Creates a host around a client that has not started, and the server it will run.
    ///
    /// Use ``start(_:)``, which also runs `Com_Init`'s steps.
    ///
    /// - Parameters:
    ///   - client: The client, with its renderer and sound system.
    ///   - server: The server.
    ///   - files: The game's files.
    ///   - link: The channel to the app.
    ///   - loopback: The packets between the server and the client.
    init(
        client: GameClient, server: ServerHost, files: GameFileSystem, link: HostLink, loopback: LoopbackTransport
    ) {
        self.client = client
        self.server = server
        self.files = files
        self.link = link
        self.loopback = loopback
    }

    /// Records a step of the frame when ``isRecordingStages`` is set.
    ///
    /// - Parameter stage: The step.
    func record(_ stage: HostStage) {
        if isRecordingStages { stages.append(stage) }
    }

    /// Returns the steps recorded since the last call and forgets them.
    ///
    /// ```swift
    /// await host.runFrame(at: 116)
    /// let frame = host.takeStages()
    /// ```
    ///
    /// - Returns: The steps, in the order they ran.
    public func takeStages() -> [HostStage] {
        defer { stages = [] }
        return stages
    }

    /// Prints what the client and the server printed since the last call, for the console's log and `stdout`.
    ///
    /// - Returns: The text.
    public func takeOutput() -> String { client.takeOutput() }

    /// A Boolean value that indicates whether frames wait for the display's refresh: `r_swapInterval` is not 0.
    var isSynchronizedToDisplay: Bool { client.variables.integer("r_swapInterval") != 0 }

    /// Publishes the host's status to the app.
    func publishStatus() {
        var status = HostStatus()
        // IN_Frame (win_input.c) keeps the mouse whenever the app is active, menus included, whose cursor moves by
        // the mouse's deltas; only the console lets it go, in a window.
        status.capturesPointer = !client.keyCatchers.contains(.console)
        status.isQuitRequested = isQuitRequested
        status.fatalError = fatalError
        status.frameCount = frameCount
        status.wantsFullScreen = client.variables.integer("r_fullscreen") != 0
        status.isSynchronizedToDisplay = isSynchronizedToDisplay
        status.isStarted = true
        link.publish(status)
    }
}

/// A step of the host's frame, which the host records for test T13.1.
///
/// ```swift
/// host.isRecordingStages = true
/// await host.runFrame(at: 100)
/// #expect(host.stages.first == .events)
/// ```
public enum HostStage: Equatable, Sendable {
    /// System events went to the client (`Com_EventLoop`'s first half).
    case events

    /// Loopback packets went to the client; the associated value is how many.
    case clientPackets(Int)

    /// Loopback packets went to the server; the associated value is how many.
    case serverPackets(Int)

    /// The command buffer ran (`Cbuf_Execute`).
    case commands

    /// A line of the command buffer went to the server.
    case serverCommand(String)

    /// The server's frame ran (`SV_Frame`), for the milliseconds given.
    case serverFrame(Int32)

    /// The client's frame ran (`CL_Frame`), for the milliseconds given.
    case clientFrame(Int32)
}
