// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Something a map places in the world, as the names and values its author gave it.
///
/// ``BSPFile/entities`` lists a map's, the world first. What an entity is and does follows from its
/// `classname`, which the game module reads; the values stay text until then.
///
/// ```swift
/// let starts = map.entities.filter { $0["classname"] == "info_player_deathmatch" }
/// ```
public struct MapEntity: Equatable, Sendable {
    /// One name and its value.
    ///
    /// ``MapEntity/pairs`` keeps them in file order.
    public struct Pair: Equatable, Sendable {
        /// The name, such as `origin`.
        public let key: String

        /// The value, such as `64 0 128`.
        public let value: String
    }

    /// The entity's names and values in file order.
    ///
    /// A name can occur more than once.
    public let pairs: [Pair]

    /// Accesses the first value with a name, whose case doesn't matter (`G_SpawnString`, `g_spawn.c`).
    ///
    /// ```swift
    /// let music = world["music"]
    /// ```
    ///
    /// - Parameter key: The name.
    /// - Returns: The value, or `nil` when the entity has no such name.
    public subscript(key: String) -> String? { pairs.first { $0.key.matchesIgnoringCase(key) }?.value }

    /// Reads the entity lump (`G_ParseSpawnVars`, `g_spawn.c`).
    ///
    /// - Parameter lump: The reader at the lump. The text ends at its first zero byte.
    /// - Returns: The entities in file order.
    /// - Throws: `MalformedDataError`, with id's words, when braces don't match or a name has no value.
    static func list(reading lump: BinaryReader) throws(MalformedDataError) -> [MapEntity] {
        var text = lump
        var tokenizer = ScriptTokenizer(bytes: try text.readBytes(text.remaining))
        var entities: [MapEntity] = []
        var start = tokenizer.offset
        while let opening = tokenizer.next() {
            guard opening.hasPrefix("{") else {
                throw lump.malformed("found \(opening) when expecting {", at: start)
            }
            entities.append(MapEntity(pairs: try pairs(from: &tokenizer, in: lump)))
            start = tokenizer.offset
        }
        return entities
    }

    /// Reads the names and values of one entity, up to its closing brace.
    ///
    /// - Parameters:
    ///   - tokenizer: The text after the opening brace, which is read past the closing one.
    ///   - lump: The reader at the lump, for error messages.
    /// - Returns: The pairs in file order.
    /// - Throws: `MalformedDataError` when the text ends first or a name has no value.
    private static func pairs(
        from tokenizer: inout ScriptTokenizer, in lump: BinaryReader
    ) throws(MalformedDataError) -> [Pair] {
        var pairs: [Pair] = []
        while true {
            let start = tokenizer.offset
            guard let key = tokenizer.next() else { throw lump.malformed("EOF without closing brace", at: start) }
            if key.hasPrefix("}") { return pairs }
            guard let value = tokenizer.next() else { throw lump.malformed("EOF without closing brace", at: start) }
            if value.hasPrefix("}") { throw lump.malformed("closing brace without data", at: start) }
            pairs.append(Pair(key: key, value: value))
        }
    }
}

extension BinaryReader {
    /// Returns an error at a position in this reader's data, for text that is parsed by itself.
    ///
    /// - Parameters:
    ///   - reason: What is wrong, in a few words.
    ///   - position: The distance in bytes from the reader to the bad text, or `nil` for the end of the data.
    /// - Returns: The error, ready to throw.
    func malformed(_ reason: String, at position: Int?) -> MalformedDataError {
        MalformedDataError(file: file, section: section, offset: offset + (position ?? remaining), reason: reason)
    }
}
