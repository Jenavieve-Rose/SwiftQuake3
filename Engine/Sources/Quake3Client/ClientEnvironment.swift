// SPDX-License-Identifier: GPL-2.0-or-later

/// The clocks the client reads.
///
/// ```swift
/// let client = GameClient(files: files, renderer: renderer, sound: sound, environment: .stopped)
/// ```
public struct ClientEnvironment: Sendable {
    /// The milliseconds since the process started (`Sys_Milliseconds`), which `timedemo` times itself with.
    public var milliseconds: @Sendable () -> Int32

    /// Creates an environment.
    ///
    /// - Parameter milliseconds: The clock.
    public init(milliseconds: @escaping @Sendable () -> Int32) { self.milliseconds = milliseconds }

    /// A clock that stands at zero, as the comparison captures' does.
    public static let stopped = ClientEnvironment(milliseconds: { 0 })
}
