// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Host
import Quake3TestSupport
import Synchronization

/// The clock a ``HostSession`` and its host's link share.
///
/// ```swift
/// let clock = SessionClock()
/// let link = HostLink { clock.time.withLock { $0 } }
/// ```
final class SessionClock: Sendable {
    /// The time, in milliseconds.
    let time = Mutex<Int32>(0)
}

/// A host started on the player's retail data with recording backends, run on a clock of the test's own.
///
/// Tests make one with ``start(commandLine:)`` and step it with ``run(frames:every:)`` or ``run(until:frames:)``.
/// The renderer and the sound system only record, so nothing needs a GPU or an audio device; the game, cgame and
/// user interface run as the retail bytecode, interpreted.
///
/// ```swift
/// let session = try await HostSession.start(commandLine: "+map q3dm1")
/// try await session.run(until: { $0.client.state == .active }, frames: 600)
/// ```
@ClientActor
final class HostSession {
    /// The host.
    let host: GameHost

    /// The folders of the game, kept until the session ends.
    let workspace: TemporaryWorkspace

    /// The calls the renderer and the sound system were given.
    let recording: CallRecording

    /// The time of the last frame, in milliseconds, which is also the engine's clock.
    private(set) var time: Int32 {
        get { clock.time.withLock { $0 } }
        set { clock.time.withLock { $0 = newValue } }
    }

    /// The session's clock, shared with the host's link so that the engine reads the session's time, never the
    /// real one: the game's random seed comes from it, so runs repeat.
    private let clock: SessionClock

    /// Called after every frame with the host, or `nil`; tests use it to keep each frame's player state.
    var onFrame: ((GameHost) -> Void)?

    /// Creates a session around a started host.
    ///
    /// - Parameters:
    ///   - host: The host.
    ///   - workspace: The folders of the game.
    ///   - recording: The recording backends' calls.
    ///   - clock: The clock the host's link reads.
    private init(host: GameHost, workspace: TemporaryWorkspace, recording: CallRecording, clock: SessionClock) {
        self.clock = clock
        self.host = host
        self.workspace = workspace
        self.recording = recording
    }

    /// Starts a host on the retail data with a recording sound system, and a recording renderer unless the test
    /// gives one.
    ///
    /// - Parameters:
    ///   - commandLine: The engine's command line.
    ///   - checksumFeed: The checksum feed every level gets, fixed so runs repeat.
    ///   - makeRenderer: Makes the renderer from the game's files, or `nil` for a recording one.
    /// - Returns: The session.
    /// - Throws: An error when the folders can't be made or the engine can't start.
    static func start(
        commandLine: String, checksumFeed: Int32 = 1234,
        makeRenderer: ((GameFileSystem) throws -> any SceneRenderer)? = nil
    ) async throws -> HostSession {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let recording = CallRecording()
        let clock = SessionClock()
        let link = HostLink { clock.time.withLock { $0 } }
        let setup = HostSetup(files: files, link: link, commandLine: commandLine, checksumFeed: { checksumFeed })
        let renderer = try makeRenderer?(files) ?? RecordingRenderer(files: files, recording: recording)
        let host = try await GameHost.start(
            setup, renderer: renderer, sound: RecordingSoundSystem(files: files, recording: recording))
        return HostSession(host: host, workspace: workspace, recording: recording, clock: clock)
    }

    /// Moves the session's clock on without running a frame, for a host that runs its own loop.
    ///
    /// - Parameter milliseconds: The time to add.
    func advanceClock(by milliseconds: Int32) { time += milliseconds }

    /// Runs frames on the session's clock.
    ///
    /// - Parameters:
    ///   - frames: The number of frames.
    ///   - milliseconds: The time between frames.
    func run(frames: Int, every milliseconds: Int32 = 16) async {
        for _ in 0..<frames {
            time += milliseconds
            await host.runFrame(at: time)
            onFrame?(host)
        }
    }

    /// Runs frames until a condition holds or the frames run out.
    ///
    /// - Parameters:
    ///   - condition: The condition, checked after each frame.
    ///   - frames: The most frames to run.
    ///   - milliseconds: The time between frames.
    /// - Returns: `true` if the condition held; otherwise, `false`.
    @discardableResult
    func run(until condition: (GameHost) -> Bool, frames: Int, every milliseconds: Int32 = 16) async -> Bool {
        for _ in 0..<frames {
            time += milliseconds
            await host.runFrame(at: time)
            onFrame?(host)
            if condition(host) { return true }
        }
        return false
    }

    /// Posts an event at the session's current time.
    ///
    /// - Parameter kind: The event.
    func post(_ kind: SystemEvent.Kind) { host.link.post(SystemEvent(time: time, kind: kind)) }
}
