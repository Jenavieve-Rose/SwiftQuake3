// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The last commands that one end sent and wants to be sure of (`reliableCommands` in `client.h` and `server.h`).
///
/// Each end repeats its commands in every message until the other says it has them. Both keep them by number, since
/// the scrambles of protocol 68 are made from them.
///
/// ```swift
/// var commands = ReliableCommands()
/// commands[65] = "say hello"  // takes the place of command 1
/// ```
public struct ReliableCommands: Sendable {
    /// How many are kept (`MAX_RELIABLE_COMMANDS`, `qcommon.h`).
    ///
    /// An end with more unconfirmed ones is lost.
    public static let capacity = 64

    /// The commands, each at its number's remainder.
    private var texts = [String](repeating: "", count: capacity)

    /// Creates a store of empty commands.
    public init() {}

    /// The command with a number.
    ///
    /// A command is cut to the 1,023 bytes that id's code has room for. Both ends have to, as the scrambles go through
    /// all of it.
    ///
    /// - Parameter number: The number. Any is safe to use, also one from another machine.
    public subscript(number: Int32) -> String {
        get { texts[Int(number) & (Self.capacity - 1)] }
        set {
            let bytes = newValue.gameBytes.prefix(MessageTextLimit.standard.rawValue - 1)
            texts[Int(number) & (Self.capacity - 1)] = String(gameBytes: bytes)
        }
    }
}
