// SPDX-License-Identifier: GPL-2.0-or-later

/// Keys and values packed into one text, as `\name\Player\rate\25000` (the `Info_` functions, `q_shared.c`).
///
/// The network protocol and the game modules pass settings around this way: user info, server info and the
/// system info in configuration strings. Each kind has a ``Size`` that the text stays under, checked when one
/// is created, so a value is never oversize. Keys are found in any case but replaced only in the same case, so
/// `name` and `Name` can both be present, and the first one is found.
///
/// ```swift
/// var info = try InfoString("\\name\\Player")
/// try info.setValue("25000", forKey: "rate")
/// info.text  // "\rate\25000\name\Player"
/// ```
public struct InfoString: Equatable, Sendable {
    /// The kind of info string, which decides its limit and the end new pairs are added to.
    public enum Size: Sendable {
        /// The ordinary kind, for user info and server info.
        ///
        /// New pairs go first.
        case standard

        /// The large kind, for the system info.
        ///
        /// New pairs go last.
        case big

        /// The size of id's buffer in bytes, which the text must stay under (`MAX_INFO_STRING` and
        /// `BIG_INFO_STRING`, `q_shared.h`).
        public var limit: Int {
            switch self {
            case .standard: 1024
            case .big: 8192
            }
        }
    }

    /// The packed text.
    public private(set) var text: String

    /// The string's kind.
    public let size: Size

    /// Creates an info string with no pairs.
    ///
    /// - Parameter size: The kind of info string.
    public init(size: Size = .standard) {
        text = ""
        self.size = size
    }

    /// Creates an info string from packed text.
    ///
    /// - Parameters:
    ///   - text: The packed text. The first key's backslash can be missing.
    ///   - size: The kind of info string.
    /// - Throws: ``EngineError/drop(_:)`` when the text is not shorter than the kind's limit.
    public init(_ text: String, size: Size = .standard) throws(EngineError) {
        guard text.unicodeScalars.count < size.limit else {
            throw .drop("Info_SetValueForKey: oversize infostring")
        }
        self.text = text
        self.size = size
    }

    /// The keys and values, in order.
    ///
    /// A last key without a value has an empty one.
    ///
    /// - Complexity: O(*n*), where *n* is the length of ``text``.
    public var pairs: [(key: String, value: String)] {
        parsedPairs().map { (String(gameBytes: $0.key), String(gameBytes: $0.value)) }
    }

    /// Returns the value of the first key that matches in any case (`Info_ValueForKey`).
    ///
    /// ```swift
    /// let rate = info.value(forKey: "rate")?.integerPrefix ?? 3000
    /// ```
    ///
    /// - Parameter key: The key to find.
    /// - Returns: The value, or `nil` when there is no such key.
    public func value(forKey key: String) -> String? {
        pairs.first { $0.key.matchesIgnoringCase(key) }?.value
    }

    /// Replaces a key's value, or adds the key (`Info_SetValueForKey`, `Info_SetValueForKey_Big`).
    ///
    /// The old pair is removed and the new one is added at the end ``size`` decides. An empty value only
    /// removes. When the new pair doesn't fit, the old one is still removed, as in id's code.
    ///
    /// ```swift
    /// try info.setValue("Player", forKey: "name")
    /// ```
    ///
    /// - Parameters:
    ///   - value: The new value.
    ///   - key: The key, in the case it is to be stored in.
    /// - Throws: ``InfoStringError`` when the key or value holds a character that would break the packing, or
    ///   when the result would be too long.
    public mutating func setValue(_ value: String, forKey key: String) throws(InfoStringError) {
        for (character, error) in InfoStringError.forbidden
        where key.unicodeScalars.contains(character) || value.unicodeScalars.contains(character) {
            throw error
        }
        removeValue(forKey: key)
        if value.isEmpty { return }
        let pair = "\\\(key)\\\(value)"
        // id allows exactly the limit, which overruns its buffer by the terminating zero.
        guard pair.unicodeScalars.count + text.unicodeScalars.count < size.limit else { throw .tooLong(size) }
        text = size == .standard ? pair + text : text + pair
    }

    /// Removes the first pair whose key matches exactly, case included (`Info_RemoveKey`).
    ///
    /// ```swift
    /// info.removeValue(forKey: "password")
    /// ```
    ///
    /// - Parameter key: The key to remove. Nothing happens when it is absent.
    public mutating func removeValue(forKey key: String) {
        let wanted = key.gameBytes[...]
        guard let pair = parsedPairs().first(where: { $0.hasValue && $0.key == wanted }) else { return }
        var bytes = text.gameBytes
        bytes.removeSubrange(pair.range)
        text = String(gameBytes: bytes)
    }

    /// Returns `true` if text can be sent as an info string; otherwise, `false` (`Info_Validate`).
    ///
    /// ```swift
    /// InfoString.isValid("\\name\\a;quit")  // false
    /// ```
    ///
    /// - Parameter text: Packed text from another machine.
    /// - Returns: `true` if it has no quote and no semicolon; otherwise, `false`.
    public static func isValid(_ text: String) -> Bool {
        !text.utf8.contains { $0 == UInt8(ascii: "\"") || $0 == UInt8(ascii: ";") }
    }

    /// One key and value, and where they are in the text.
    private struct Pair {
        /// The bytes between the first backslash and the second.
        var key: ArraySlice<UInt8>

        /// The bytes after the second backslash.
        var value: ArraySlice<UInt8>

        /// A Boolean value that indicates whether the key is followed by a backslash.
        var hasValue: Bool

        /// The whole pair's position, with its leading backslash.
        var range: Range<Int>
    }

    /// Returns the pairs in the text.
    ///
    /// - Returns: The pairs in order. A lone backslash at the end makes none.
    private func parsedPairs() -> [Pair] {
        let separator = UInt8(ascii: "\\")
        let bytes = text.gameBytes
        var pairs: [Pair] = []
        var start = 0
        while start < bytes.count {
            let keyStart = bytes[start] == separator ? start + 1 : start
            let keyEnd = bytes[keyStart...].firstIndex(of: separator) ?? bytes.count
            let valueStart = min(keyEnd + 1, bytes.count)
            let valueEnd = bytes[valueStart...].firstIndex(of: separator) ?? bytes.count
            if keyStart == bytes.count { break }
            pairs.append(
                Pair(
                    key: bytes[keyStart..<keyEnd], value: bytes[valueStart..<valueEnd],
                    hasValue: keyEnd < bytes.count, range: start..<valueEnd))
            start = valueEnd
        }
        return pairs
    }
}

/// The reason a pair could not be added to an ``InfoString``.
///
/// Nothing stops when one is thrown: the caller prints ``message`` and goes on without the pair.
///
/// ```swift
/// do { try info.setValue(value, forKey: key) } catch { print(error.message) }
/// ```
public enum InfoStringError: Error, Equatable, Sendable {
    /// The key or value holds a backslash, which separates keys from values.
    case containsBackslash

    /// The key or value holds a semicolon, which separates console commands.
    case containsSemicolon

    /// The key or value holds a double quote, which delimits console arguments.
    case containsQuote

    /// The pair would make an info string of the given kind reach its limit.
    case tooLong(InfoString.Size)

    /// The characters a key or value can't hold and their errors, in the order id checks them.
    static let forbidden: [(character: Unicode.Scalar, error: InfoStringError)] = [
        ("\\", .containsBackslash), (";", .containsSemicolon), ("\"", .containsQuote),
    ]

    /// The line id's code prints, with its line break.
    public var message: String {
        switch self {
        case .containsBackslash: "Can't use keys or values with a \\\n"
        case .containsSemicolon: "Can't use keys or values with a semicolon\n"
        case .containsQuote: "Can't use keys or values with a \"\n"
        case .tooLong(.standard): "Info string length exceeded\n"
        case .tooLong(.big): "BIG Info string length exceeded\n"
        }
    }
}
