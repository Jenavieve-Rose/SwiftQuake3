// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// What the server reads from outside the game: the clocks and the numbers it makes up.
///
/// The engine passes the real ones. Tests and captures pass ``stopped``, so that every run gives the same results;
/// id's capture program stops its clock the same way (`Reference/id/server.c`).
///
/// ```swift
/// let environment = ServerEnvironment(milliseconds: { 0 }, now: { .now }, checksumFeed: { .random(in: .min ... .max) })
/// ```
public struct ServerEnvironment: Sendable {
    /// Returns the engine's clock in milliseconds since an arbitrary start (`Sys_Milliseconds`).
    public var milliseconds: @Sendable () -> Int32

    /// Returns the date and time for the game's records (`Com_RealTime`).
    public var now: @Sendable () -> Date

    /// Returns the number that a new map's pure checksums are mixed with (`sv.checksumFeed`).
    public var checksumFeed: @Sendable () -> Int32

    /// Creates an environment.
    ///
    /// - Parameters:
    ///   - milliseconds: Called for the engine's clock.
    ///   - now: Called for the date and time.
    ///   - checksumFeed: Called once for each map, for a number that clients can't guess.
    public init(
        milliseconds: @escaping @Sendable () -> Int32, now: @escaping @Sendable () -> Date,
        checksumFeed: @escaping @Sendable () -> Int32
    ) {
        self.milliseconds = milliseconds
        self.now = now
        self.checksumFeed = checksumFeed
    }

    /// An environment whose clock stands still at zero on the first second of 1970, and whose checksum feed is 0.
    public static let stopped = ServerEnvironment(
        milliseconds: { 0 }, now: { Date(timeIntervalSince1970: 0) }, checksumFeed: { 0 })
}
