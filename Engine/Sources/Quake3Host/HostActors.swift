// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The actor that owns the server, its game module and the bot library (design decision D-11).
///
/// Its executor is a serial dispatch queue of its own at user-interactive priority, so server work never shares a
/// thread with the client's, and never runs on the main thread. ``ServerHost`` is isolated to it; the host reaches
/// the server only through ``ServerHost``'s methods, which take and return `Sendable` values.
///
/// ```swift
/// @ServerActor func spawnLevel() { … }
/// ```
@globalActor
public actor ServerActor {
    /// The one instance, which every `@ServerActor` declaration shares.
    public static let shared = ServerActor()

    /// The queue that runs the actor's jobs one after another.
    private let queue = DispatchSerialQueue(label: "SwiftQuake3.server", qos: .userInteractive)

    /// The executor made from ``queue``.
    ///
    /// An unowned executor is an unsafe reference; it is safe here because the queue is a constant of the actor,
    /// which lives as long as the program.
    public nonisolated var unownedExecutor: UnownedSerialExecutor { unsafe queue.asUnownedSerialExecutor() }
}

/// The actor that owns the client, its console and command buffer, prediction, and the cgame and user interface
/// (design decision D-11).
///
/// ``GameHost`` is isolated to it, because `Com_Frame` (`common.c`) and the client shared a thread in 1.32b and the
/// command buffer is the console's. Its executor is a serial dispatch queue of its own at user-interactive
/// priority, never the main thread.
///
/// ```swift
/// let host = try await GameHost.start(with: setup)
/// ```
@globalActor
public actor ClientActor {
    /// The one instance, which every `@ClientActor` declaration shares.
    public static let shared = ClientActor()

    /// The queue that runs the actor's jobs one after another.
    private let queue = DispatchSerialQueue(label: "SwiftQuake3.client", qos: .userInteractive)

    /// The executor made from ``queue``.
    ///
    /// An unowned executor is an unsafe reference; it is safe here because the queue is a constant of the actor,
    /// which lives as long as the program.
    public nonisolated var unownedExecutor: UnownedSerialExecutor { unsafe queue.asUnownedSerialExecutor() }
}
