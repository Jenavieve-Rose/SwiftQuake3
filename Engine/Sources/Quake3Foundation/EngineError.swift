// SPDX-License-Identifier: GPL-2.0-or-later

/// An error that stops what the engine is doing, with how far it has to unwind.
///
/// These replace id's `Com_Error` and its `longjmp` (`common.c`, levels from `q_shared.h`). Code throws one,
/// and only the host loop catches it: every case except ``fatal(_:)`` returns the player to the menu or
/// console with the engine still running.
///
/// ```swift
/// throw EngineError.drop("Couldn't load maps/q3dm99.bsp")
/// ```
public enum EngineError: Error, Equatable, Sendable {
    /// The engine can't go on: it prints the message and quits (`ERR_FATAL`).
    case fatal(String)

    /// The current game ends with an error on the console, and the engine keeps running (`ERR_DROP`).
    case drop(String)

    /// The server ended the connection, which is not shown as an error (`ERR_SERVERDISCONNECT`).
    case serverDisconnect(String)

    /// The client leaves the game without a server's word (`ERR_DISCONNECT`).
    case disconnect(String)

    /// The text to show, without a line break at its end.
    public var message: String {
        switch self {
        case .fatal(let message), .drop(let message), .serverDisconnect(let message), .disconnect(let message):
            message
        }
    }
}
