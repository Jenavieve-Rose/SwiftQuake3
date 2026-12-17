// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`ClientName`, `ClientSkin`, `ClientFromName`, `ClientOnSameTeamFromName`, `stristr`,
// `EasyClientName`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: players' names

extension NativeGame {
    /// The size of the buffer the bot AI reads a player's configuration string into (`MAX_INFO_STRING`).
    static let botInformationCapacity = 1024

    /// The size of the buffer in which `EasyClientName` cleans a name.
    ///
    /// id's buffer is `name[128]`.
    static let easyNameCapacity = 128

    /// Returns a player's configuration string as the bot AI reads it, cut to its buffer (`trap_GetConfigstring`
    /// into `char buf[MAX_INFO_STRING]`).
    ///
    /// - Parameter client: The player's client number, within the configuration strings' player range.
    /// - Returns: The `CS_PLAYERS` string, at most 1,023 bytes.
    /// - Throws: `EngineError` when the engine fails.
    func botPlayerInformation(_ client: Int) throws(EngineError) -> String {
        let text = try services.configurationString(at: GameConfigurationStrings.players + client)
        let bytes = text.gameBytes
        guard bytes.count >= Self.botInformationCapacity else { return text }
        return String(gameBytes: bytes.prefix(Self.botInformationCapacity - 1))
    }

    /// Returns a player's name without colours, cut to a buffer (`ClientName`).
    ///
    /// ```swift
    /// let name = try clientName(client, capacity: 36)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The player's client number.
    ///   - capacity: The size of id's buffer: the name keeps at most `capacity - 1` bytes before its colours go.
    /// - Returns: The name, or `[client out of range]` after an error print for a number outside the clients.
    /// - Throws: `EngineError` when the engine fails.
    func clientName(_ client: Int, capacity: Int) throws(EngineError) -> String {
        guard (0..<Self.clientLimit).contains(client) else {
            try botPrint(.error, "ClientName: client out of range\n")
            return "[client out of range]"
        }
        let name = Self.value(of: "n", in: try botPlayerInformation(client)).gameBytes
        return String(gameBytes: name.prefix(max(capacity - 1, 0))).withoutColourCodes
    }

    /// Returns a player's model and skin, cut to a buffer (`ClientSkin`).
    ///
    /// - Parameters:
    ///   - client: The player's client number.
    ///   - capacity: The size of id's buffer: the text keeps at most `capacity - 1` bytes.
    /// - Returns: The `model` value, such as `sarge/default`, or `[client out of range]` after an error print.
    /// - Throws: `EngineError` when the engine fails.
    func clientSkin(_ client: Int, capacity: Int) throws(EngineError) -> String {
        guard (0..<Self.clientLimit).contains(client) else {
            try botPrint(.error, "ClientSkin: client out of range\n")
            return "[client out of range]"
        }
        let skin = Self.value(of: "model", in: try botPlayerInformation(client)).gameBytes
        return String(gameBytes: skin.prefix(max(capacity - 1, 0)))
    }

    /// Returns the first player whose name matches, ignoring case and colours (`ClientFromName`).
    ///
    /// id cleans the whole configuration string of colours before it reads the name, and looks at the clients
    /// below `sv_maxclients`.
    ///
    /// ```swift
    /// let leader = try clientNumber(named: bots.states[client].team.leader)
    /// ```
    ///
    /// - Parameter name: The name to find.
    /// - Returns: The player's client number, or -1 when no player has the name.
    /// - Throws: `EngineError` when the engine fails.
    func clientNumber(named name: String) throws(EngineError) -> Int {
        for client in 0..<botNameSearchLimit() {
            let information = try botPlayerInformation(client).withoutColourCodes
            if Self.value(of: "n", in: information).matchesIgnoringCase(name) { return client }
        }
        return -1
    }

    /// Returns the first teammate of a bot whose name matches, ignoring case and colours
    /// (`ClientOnSameTeamFromName`).
    ///
    /// - Parameters:
    ///   - name: The name to find.
    ///   - client: The bot's client number.
    /// - Returns: The teammate's client number, or -1 when no teammate has the name.
    /// - Throws: `EngineError` when the engine fails.
    func teammate(named name: String, of client: Int) throws(EngineError) -> Int {
        for other in 0..<botNameSearchLimit() {
            guard try isSameTeam(client, entity: other) else { continue }
            let information = try botPlayerInformation(other).withoutColourCodes
            if Self.value(of: "n", in: information).matchesIgnoringCase(name) { return other }
        }
        return -1
    }

    /// Returns where a pattern first appears in a text, ignoring the case of ASCII letters (`stristr`).
    ///
    /// As in id, an empty text has no match, and an empty pattern matches at the start of any other text.
    ///
    /// ```swift
    /// NativeGame.offsetIgnoringCase(of: "BLUE", in: "the blue flag")  // 4
    /// ```
    ///
    /// - Parameters:
    ///   - pattern: The text to look for.
    ///   - text: The text to look in.
    /// - Returns: The byte offset of the first match, or `nil` when there is none.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    static func offsetIgnoringCase(of pattern: String, in text: String) throws(EngineError) -> Int? {
        let wanted = pattern.gameBytes
        let bytes = text.gameBytes
        for start in bytes.indices {
            var index = 0
            while index < wanted.count && start + index < bytes.count {
                if wanted[index].uppercasedASCII != bytes[start + index].uppercasedASCII { break }
                index += 1
            }
            if index == wanted.count { return start }
        }
        return nil
    }

    /// Returns a player's name the way a bot types it in chat: no spaces, clan tag or "Mr", lower case letters,
    /// digits and underscores only (`EasyClientName`).
    ///
    /// ```swift
    /// // A player named "^1[TAG]Mr Big One" is "bigone".
    /// let easy = try easyClientName(client, capacity: 36)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The player's client number.
    ///   - capacity: The size of id's buffer: the result keeps at most `capacity - 1` bytes.
    /// - Returns: The easy name.
    /// - Throws: `EngineError` when the engine fails.
    func easyClientName(_ client: Int, capacity: Int) throws(EngineError) -> String {
        var name = try clientName(client, capacity: Self.easyNameCapacity).gameBytes.map { $0 & 127 }
        name.removeAll { $0 == UInt8(ascii: " ") }
        Self.removeClanTag(from: &name)
        if name.count >= 2, name[0] | 0x20 == UInt8(ascii: "m"), name[1] | 0x20 == UInt8(ascii: "r") {
            name.removeFirst(2)
        }
        var kept: [UInt8] = []
        for byte in name {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"):
                kept.append(byte)
            case UInt8(ascii: "A")...UInt8(ascii: "Z"):
                kept.append(byte + 32)
            default:
                continue
            }
        }
        return String(gameBytes: kept.prefix(max(capacity - 1, 0)))
    }

    /// Removes the text from the first `[` to the first `]`, or from the first `]` to the first `[`, both included,
    /// as `EasyClientName` takes out a `[x]` or `]x[` clan tag.
    ///
    /// - Parameter name: The name's bytes; left alone unless it holds both brackets.
    private static func removeClanTag(from name: inout [UInt8]) {
        guard let open = name.firstIndex(of: UInt8(ascii: "[")),
            let close = name.firstIndex(of: UInt8(ascii: "]"))
        else { return }
        name.removeSubrange(min(open, close)...max(open, close))
    }

    /// Returns how many client numbers `ClientFromName` and `ClientOnSameTeamFromName` look at: `sv_maxclients`,
    /// at most `MAX_CLIENTS`.
    ///
    /// id reads `sv_maxclients` once into a static; the variable is latched, so it doesn't change while the module
    /// is loaded.
    ///
    /// - Returns: The number of clients to search.
    private func botNameSearchLimit() -> Int {
        max(0, min(Int(services.variableInteger("sv_maxclients")), Self.clientLimit))
    }
}
