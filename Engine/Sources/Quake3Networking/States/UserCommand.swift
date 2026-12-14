// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What a player did during one frame (`usercmd_t`, `q_shared.h`).
///
/// The client sends these, never places or speeds, and the server works out the movement.
///
/// ```swift
/// var command = UserCommand()
/// command.serverTime = 1016
/// command.forward = 127
/// ```
public struct UserCommand: Equatable, Sendable {
    /// The server time the command is for, in milliseconds.
    public var serverTime: Int32 = 0

    /// The angles of the view, 65,536 to a turn.
    public var angles = SIMD3<Int32>()

    /// The buttons held down, a bit each.
    public var buttons: Int32 = 0

    /// The weapon the player wants.
    public var weapon: UInt8 = 0

    /// The speed forwards, -127 to 127 (`forwardmove`).
    public var forward: Int8 = 0

    /// The speed to the right, -127 to 127 (`rightmove`).
    public var right: Int8 = 0

    /// The speed up, -127 to 127 (`upmove`).
    public var up: Int8 = 0

    /// Creates a command that does nothing.
    public init() {}

    /// Returns the key that a packet's commands are scrambled with (`CL_WritePacket` in `cl_input.c`, `SV_UserMove` in
    /// `sv_client.c`).
    ///
    /// It depends on things a cheat between client and server doesn't know. The client has the text as
    /// ``MessageReader/readText(limit:)`` gives it, so this uses that form on both sides. id's server uses the text
    /// before it was sent, and misreads every command after one with a percent sign.
    ///
    /// ```swift
    /// let key = UserCommand.key(checksumFeed: feed, acknowledgedMessage: 12, lastServerCommand: "cs 5 \"1\"")
    /// ```
    ///
    /// - Parameters:
    ///   - checksumFeed: The number in the game state that pure checksums start from.
    ///   - acknowledgedMessage: The number of the last message the client got.
    ///   - lastServerCommand: The last reliable command the client got.
    /// - Returns: The key.
    public static func key(checksumFeed: Int32, acknowledgedMessage: Int32, lastServerCommand: String) -> Int32 {
        let received = String(gameBytes: lastServerCommand.gameBytes.map(\.filteredForMessages))
        return checksumFeed ^ acknowledgedMessage ^ hash(of: received, limit: 32)
    }

    /// Returns a number for the start of a text (`Com_HashKey`, `common.c`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - limit: The most bytes to use.
    /// - Returns: The number.
    static func hash(of text: String, limit: Int) -> Int32 {
        var hash: Int32 = 0
        for (index, byte) in text.gameBytes.prefix(limit).enumerated() {
            if byte == 0 { break }
            // The sum can't overflow for 32 bytes, but the limit is the caller's. id's `char` is signed.
            hash &+= Int32(Int8(bitPattern: byte)) &* Int32(truncatingIfNeeded: 119 + index)
        }
        return hash ^ (hash >> 10) ^ (hash >> 20)
    }
}

extension UInt8 {
    /// The byte, or a dot in the place of one that messages don't carry: a percent sign and anything above 127.
    var filteredForMessages: UInt8 {
        self > 127 || self == UInt8(ascii: "%") ? UInt8(ascii: ".") : self
    }
}
