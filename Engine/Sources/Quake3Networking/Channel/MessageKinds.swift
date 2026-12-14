// SPDX-License-Identifier: GPL-2.0-or-later

/// The kinds of part that a message from a server is made of (`svc_ops_e`, `qcommon.h`).
///
/// ```swift
/// guard let kind = ServerMessageKind(rawValue: try message.read()) else { throw message.malformed("bad part") }
/// ```
public enum ServerMessageKind: UInt8, CaseIterable, Sendable {
    /// Nothing that has a meaning.
    case bad = 0

    /// Nothing, to keep the connection alive.
    case nothing = 1

    /// The whole state of the game, at the start and after a map change.
    case gameState = 2

    /// A configuration string. Only inside a game state.
    case configurationString = 3

    /// An entity's first state. Only inside a game state.
    case baseline = 4

    /// A reliable command and its number.
    case command = 5

    /// A piece of a file.
    case download = 6

    /// What a client can see.
    case snapshot = 7

    /// The end of the message, or of a game state's list.
    case end = 8
}

/// The kinds of part that a message from a client is made of (`clc_ops_e`, `qcommon.h`).
///
/// ```swift
/// message.write(ClientMessageKind.end.rawValue)
/// ```
public enum ClientMessageKind: UInt8, CaseIterable, Sendable {
    /// Nothing that has a meaning.
    case bad = 0

    /// Nothing, to keep the connection alive.
    case nothing = 1

    /// Commands of the player, from one who has the last snapshot.
    case move = 2

    /// Commands of the player, from one who needs a whole snapshot next.
    case moveWithoutDelta = 3

    /// A reliable command and its number.
    case command = 4

    /// The end of the message.
    case end = 5
}
