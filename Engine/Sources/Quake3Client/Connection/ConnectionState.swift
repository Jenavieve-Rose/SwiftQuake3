// SPDX-License-Identifier: GPL-2.0-or-later

/// How far the client is with a server or a demo (`connstate_t`, `q_shared.h`).
///
/// The raw values are id's, which the modules read with `GetClientState` and the recordings write. A client goes
/// up the list as it connects, loads and plays, and back to ``disconnected`` when it leaves.
///
/// ```swift
/// if client.state >= .connected { client.addReliableCommand("disconnect") }
/// ```
public enum ConnectionState: Int32, Comparable, Sendable {
    /// The client hasn't started.
    case uninitialized = 0

    /// There is no server: the main menu or the console.
    case disconnected = 1

    /// The client waits for the authorize server (not used).
    case authorizing = 2

    /// The client sends `getchallenge` until a server answers.
    case connecting = 3

    /// The client sends `connect` with the server's challenge until the server answers.
    case challenging = 4

    /// The server took the client, which waits for the game state.
    case connected = 5

    /// The client has the game state and loads the level.
    case loading = 6

    /// The level is loaded; the client waits for its first snapshot.
    case primed = 7

    /// The client plays.
    case active = 8

    /// A cinematic plays.
    case cinematic = 9

    /// Returns `true` if `left` comes before `right` in a connection's progress; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - left: A state.
    ///   - right: Another state.
    /// - Returns: Whether `left` has the lower raw value.
    public static func < (left: ConnectionState, right: ConnectionState) -> Bool { left.rawValue < right.rawValue }
}
