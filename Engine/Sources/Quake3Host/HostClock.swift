// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
import Quake3Foundation

/// The clock that decides when the host runs its next frame (`Com_Frame`, `common.c`).
///
/// The host reads the time again and again while it handles events, and passes each reading here. A frame
/// starts once enough time has passed for the frame rate that ``FramePacing`` allows.
///
/// ```swift
/// let pacing = FramePacing(variables: host.variables)
/// if let elapsed = clock.advance(to: now, pacing: pacing) {
///     let frame = pacing.gameTime(for: elapsed)
///     runServer(for: frame.milliseconds)
/// }
/// ```
public struct HostClock: Equatable, Sendable {
    /// The time the last frame started at, in milliseconds.
    private var lastFrameTime: Int32 = 0

    /// Creates a clock whose last frame was at time 0.
    public init() {}

    /// Starts a frame if it is time for one.
    ///
    /// A time before the last frame's, as when the system's clock is set back, becomes the new starting point.
    ///
    /// ```swift
    /// guard let elapsed = clock.advance(to: now, pacing: pacing) else { return }
    /// ```
    ///
    /// - Parameters:
    ///   - time: The current time in milliseconds.
    ///   - pacing: The frame rate's limits.
    /// - Returns: The milliseconds since the last frame, or `nil` when it is too soon.
    public mutating func advance(to time: Int32, pacing: FramePacing) -> Int32? {
        lastFrameTime = min(lastFrameTime, time)
        let elapsed = time &- lastFrameTime
        guard elapsed >= pacing.minimumFrameTime else { return nil }
        lastFrameTime = time
        return elapsed
    }
}

/// The settings that limit the frame rate and change how fast the game's time passes.
///
/// Create one at the start of each frame, and another after the frame's commands have run, since they can
/// change the variables it reads: `com_maxfps`, `timescale`, `fixedtime`, `timedemo`, `com_cameraMode`,
/// `dedicated` and `sv_running`.
///
/// ```swift
/// FramePacing(variables: variables).minimumFrameTime  // 11, for com_maxfps 85
/// ```
public struct FramePacing: Equatable, Sendable {
    /// The longest frame the game sees, in milliseconds (`Com_ModifyMsec`, `common.c`).
    private static let longestFrame: Int32 = 5000

    /// The longest frame while the player hosts the game, so that a pause doesn't throw anyone off a ledge.
    private static let longestLocalFrame: Int32 = 200

    /// The length from which a dedicated server reports a slow frame.
    private static let hitchLength: Int32 = 500

    /// The least time from one frame to the next, in milliseconds.
    public let minimumFrameTime: Int32

    /// The time from one frame's start to the next that `com_maxfps` asks for, or `nil` when the rate isn't
    /// limited (`com_maxfps` 0, a timedemo or a dedicated server).
    ///
    /// ``FrameSchedule`` spaces frames by this exact interval; ``minimumFrameTime`` is the same limit in id's
    /// whole milliseconds, rounded down.
    public let frameInterval: Duration?

    /// The length every frame counts as, or 0 for its real length (`fixedtime`).
    private let fixedTime: Int32

    /// The speed of the game's time, where 1 is normal (`timescale`).
    private let timescale: Float

    /// A Boolean value that indicates whether a recorded camera path drives the time (`com_cameraMode`).
    private let isCameraMode: Bool

    /// A Boolean value that indicates whether this is a server without a player.
    private let isDedicated: Bool

    /// A Boolean value that indicates whether a server runs here.
    private let isServerRunning: Bool

    /// Reads the settings.
    ///
    /// - Parameter variables: The console's variables.
    public init(variables: ConsoleVariables) {
        isDedicated = variables.integer("dedicated") != 0
        isServerRunning = variables.integer("sv_running") != 0
        isCameraMode = variables.integer("com_cameraMode") != 0
        fixedTime = variables.integer("fixedtime")
        timescale = variables.number("timescale")
        let frameRate = variables.integer("com_maxfps")
        let isLimited = !isDedicated && frameRate > 0 && variables.integer("timedemo") == 0
        minimumFrameTime = isLimited ? 1000 / frameRate : 1
        frameInterval = isLimited ? .seconds(1) / Int(frameRate) : nil
    }

    /// Returns the time a frame lasts for the game (`Com_ModifyMsec`, `common.c`).
    ///
    /// ```swift
    /// let frame = pacing.gameTime(for: elapsed)
    /// if let warning = frame.warning { host.print(warning) }
    /// ```
    ///
    /// - Parameter elapsed: The real time since the last frame, in milliseconds.
    /// - Returns: The game's time in milliseconds, and a line to print when a dedicated server was slow.
    public func gameTime(for elapsed: Int32) -> (milliseconds: Int32, warning: String?) {
        var length = elapsed
        if fixedTime != 0 {
            length = fixedTime
        } else if timescale != 0 || isCameraMode {
            length = Int32(truncatingLikeX86: Double(Float(elapsed) * timescale))
        }
        if length < 1, timescale != 0 { length = 1 }

        let isSlow = isDedicated && length > Self.hitchLength
        let warning = isSlow ? "Hitch warning: \(length) msec frame time\n" : nil
        let isLocalGame = !isDedicated && isServerRunning
        return (min(length, isLocalGame ? Self.longestLocalFrame : Self.longestFrame), warning)
    }
}
