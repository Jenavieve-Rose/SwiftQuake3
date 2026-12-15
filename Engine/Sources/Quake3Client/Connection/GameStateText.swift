// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The configuration strings of a level, packed as id's client keeps them (`gameState_t`, `q_shared.h`).
///
/// The server sends them all in the game state, and changes one at a time with `cs` commands. The strings sit one
/// after another in ``data``, each ending with a zero byte; ``offsets`` gives where each starts, and 0, where the
/// data starts with a zero byte, means the string is empty. The cgame copies the whole structure into its memory
/// (`trap_GetGameState`), so its bytes must be id's.
///
/// ```swift
/// var strings = GameStateText()
/// try strings.set(0, to: "\\mapname\\q3dm17")
/// strings.string(at: 0)  // "\mapname\q3dm17"
/// ```
public struct GameStateText: Equatable, Sendable {
    /// The number of configuration strings (`MAX_CONFIGSTRINGS`).
    public static let count = 1024

    /// The room for the strings' bytes (`MAX_GAMESTATE_CHARS`).
    public static let capacity = 16000

    /// The size of id's structure, in bytes: the offsets, the data and the count.
    public static let layoutSize = 4 * count + capacity + 4

    /// Where each string starts in ``data``; 0 for an empty one.
    public private(set) var offsets = [Int32](repeating: 0, count: count)

    /// The strings' bytes, each followed by a zero byte, after one zero byte for the empty strings.
    public private(set) var data: [UInt8] = [0]

    /// Creates the strings of no level: all empty.
    public init() {}

    /// Returns the string at `index`, or an empty string for an index out of range.
    ///
    /// - Parameter index: The string's number, 0 to 1023.
    /// - Returns: The string's bytes as game text.
    public func string(at index: Int) -> String {
        guard offsets.indices.contains(index) else { return "" }
        return String(gameBytes: bytes(at: index))
    }

    /// Returns the bytes of the string at `index`, without the zero byte.
    ///
    /// - Parameter index: The string's number, 0 to 1023.
    /// - Returns: The bytes.
    func bytes(at index: Int) -> ArraySlice<UInt8> {
        let start = Int(offsets[index])
        let end = data[start...].firstIndex(of: 0) ?? data.count
        return data[start..<end]
    }

    /// Adds a string to the end of the data and points `index` at it, as the game state does
    /// (`CL_ParseGamestate`, `cl_parse.c`).
    ///
    /// Strings are only added: a second string for the same number leaves the first one's bytes in the data.
    ///
    /// - Parameters:
    ///   - index: The string's number, 0 to 1023.
    ///   - text: The string.
    /// - Throws: `EngineError.drop(_:)` when the number is out of range or the data is full.
    public mutating func append(_ index: Int, _ text: String) throws(EngineError) {
        guard offsets.indices.contains(index) else { throw .drop("configstring > MAX_CONFIGSTRINGS") }
        let bytes = text.gameBytes.prefix { $0 != 0 }
        guard bytes.count + 1 + data.count <= Self.capacity else { throw .drop("MAX_GAMESTATE_CHARS exceeded") }
        offsets[index] = Int32(data.count)
        data += bytes
        data.append(0)
    }

    /// Changes one string, packing the data again from the start (`CL_ConfigstringModified`, `cl_cgame.c`).
    ///
    /// - Parameters:
    ///   - index: The string's number, 0 to 1023.
    ///   - text: The new string.
    /// - Returns: `true` if the string changed; otherwise, `false`.
    /// - Throws: `EngineError.drop(_:)` when the number is out of range or the strings don't fit.
    @discardableResult
    public mutating func set(_ index: Int, to text: String) throws(EngineError) -> Bool {
        guard offsets.indices.contains(index) else { throw .drop("configstring > MAX_CONFIGSTRINGS") }
        let new = Array(text.gameBytes.prefix { $0 != 0 })
        guard Array(bytes(at: index)) != new else { return false }
        let old = self
        self = GameStateText()
        for number in 0..<Self.count {
            let bytes = number == index ? new[...] : old.bytes(at: number)
            guard !bytes.isEmpty else { continue }
            guard bytes.count + 1 + data.count <= Self.capacity else {
                throw .drop("MAX_GAMESTATE_CHARS exceeded")
            }
            offsets[number] = Int32(data.count)
            data += bytes
            data.append(0)
        }
        return true
    }

    /// The bytes of id's structure, with the unused room as zeros.
    public var layoutBytes: [UInt8] {
        var bytes = offsets.flatMap { offset -> [UInt8] in
            let bits = UInt32(bitPattern: offset)
            return [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        }
        bytes += data + [UInt8](repeating: 0, count: Self.capacity - data.count)
        let count = UInt32(data.count)
        bytes += [UInt8(count & 0xff), UInt8(count >> 8 & 0xff), UInt8(count >> 16 & 0xff), UInt8(count >> 24)]
        return bytes
    }
}
