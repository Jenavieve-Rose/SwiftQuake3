// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The texts that a server keeps the same on every client (`configstrings`, `server.h`).
///
/// Each has a number whose meaning the game module chooses, apart from ``serverInformation`` and
/// ``systemInformation``. A client gets all of them when it joins, and later the ones that change.
///
/// ```swift
/// var strings = ConfigurationStrings()
/// if try strings.set("Arena Gate", at: 3) {
///     for command in ConfigurationStrings.updateCommands(for: strings[3], at: 3) { send(command) }
/// }
/// ```
public struct ConfigurationStrings: Equatable, Sendable {
    /// How many there are (`MAX_CONFIGSTRINGS`, `q_shared.h`).
    public static let count = 1024

    /// The number of the text with the variables that anyone may ask for (`CS_SERVERINFO`).
    public static let serverInformation = 0

    /// The number of the text with the variables that clients must share (`CS_SYSTEMINFO`).
    public static let systemInformation = 1

    /// The configstring that holds the server time a warmup ends at, which a delayed `map_restart` sets
    /// (`CS_WARMUP`, `bg_public.h`).
    public static let warmup = 5

    /// The size from which an update needs more than one command (`maxChunkSize`, `sv_init.c`).
    private static let partSize = 1000

    /// The texts by number.
    private var texts = [String](repeating: "", count: count)

    /// Creates a set of empty texts.
    public init() {}

    /// The text with a number, or an empty one when no text can have that number.
    ///
    /// - Parameter index: The number.
    public subscript(index: Int) -> String {
        texts.indices.contains(index) ? texts[index] : ""
    }

    /// Changes a text (`SV_SetConfigstring`).
    ///
    /// - Parameters:
    ///   - text: The new text.
    ///   - index: Its number.
    /// - Returns: `true` if the text is another than before; otherwise, `false`, and clients need no update.
    /// - Throws: `EngineError.drop` when no text can have that number.
    public mutating func set(_ text: String, at index: Int) throws(EngineError) -> Bool {
        guard texts.indices.contains(index) else { throw .drop("SV_SetConfigstring: bad index \(index)") }
        guard texts[index] != text else { return false }
        texts[index] = text
        return true
    }

    /// Returns the commands that tell a client about a change.
    ///
    /// One command is enough for most texts. A longer one goes out as a first part (`bcs0`), middle parts (`bcs1`) and
    /// a last part (`bcs2`), which the client joins again.
    ///
    /// - Parameters:
    ///   - text: The new text.
    ///   - index: Its number.
    /// - Returns: The commands in the order they have to arrive.
    public static func updateCommands(for text: String, at index: Int) -> [String] {
        let bytes = text.gameBytes
        guard bytes.count >= partSize else { return ["cs \(index) \"\(text)\"\n"] }
        return stride(from: 0, to: bytes.count, by: partSize - 1).map { start in
            let name = start == 0 ? "bcs0" : bytes.count - start < partSize ? "bcs2" : "bcs1"
            let part = String(gameBytes: bytes.dropFirst(start).prefix(partSize - 1))
            return "\(name) \(index) \"\(part)\"\n"
        }
    }
}
