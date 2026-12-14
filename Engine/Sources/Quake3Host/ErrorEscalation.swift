// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The rule that turns a stream of errors into a fatal one (`Com_Error`, `common.c`).
///
/// An error normally drops the player to the menu. If the menu itself fails, that would repeat for ever, so
/// the fourth error that follows another within 100 milliseconds ends the engine.
///
/// ```swift
/// do { try runFrame() } catch { recover(from: escalation.escalate(error, at: now)) }
/// ```
public struct ErrorEscalation: Equatable, Sendable {
    /// The time within which an error counts as following the last one, in milliseconds.
    private static let window: Int32 = 100

    /// The number of errors that may follow one another.
    private static let limit = 3

    /// The time of the last error.
    private var lastErrorTime: Int32 = 0

    /// The number of errors that followed another within the window.
    private var count = 0

    /// Creates a rule that has seen no errors.
    public init() {}

    /// Records an error and returns the one to act on.
    ///
    /// ```swift
    /// let error = escalation.escalate(error, at: now)
    /// ```
    ///
    /// - Parameters:
    ///   - error: The error a frame threw.
    ///   - time: The current time in milliseconds.
    /// - Returns: The same error, or a fatal one with its message when there were too many.
    public mutating func escalate(_ error: EngineError, at time: Int32) -> EngineError {
        count = time &- lastErrorTime < Self.window ? count + 1 : 0
        lastErrorTime = time
        return count > Self.limit ? .fatal(error.message) : error
    }
}
