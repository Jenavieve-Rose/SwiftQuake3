// SPDX-License-Identifier: GPL-2.0-or-later

/// A pattern that picks names from a list, as `cmdlist`, `cvarlist` and `dir` use it (`Com_Filter`, `common.c`).
///
/// `*` matches any run of characters, `?` any one character, and `[a-c]` or `[xyz]` one of a set. Case is
/// ignored. A name matches once the whole pattern is used up, whatever follows, so `ma` matches `map`. The
/// text after a `*` is looked for once, at its first occurrence: `*a*b` finds no match in `xxbxxa`.
///
/// ```swift
/// WildcardPattern("com_*fps").matches("com_maxfps")  // true
/// ```
public struct WildcardPattern: Sendable {
    /// The pattern's bytes, in upper case.
    private let pattern: [UInt8]

    /// Creates a pattern.
    ///
    /// - Parameter text: The pattern as typed at the console.
    public init(_ text: String) {
        pattern = text.gameBytes.map(\.uppercasedASCII)
    }

    /// Returns `true` if the pattern matches the start of `name`; otherwise, `false`.
    ///
    /// ```swift
    /// WildcardPattern("r_[a-c]x").matches("r_bx")  // true
    /// ```
    ///
    /// - Parameter name: The name to test.
    /// - Returns: `true` if the name matches; otherwise, `false`.
    public func matches(_ name: String) -> Bool {
        let name = name.gameBytes.map(\.uppercasedASCII)
        var position = 0
        var index = 0
        while index < pattern.count {
            switch pattern[index] {
            case UInt8(ascii: "*"):
                let literal = pattern[(index + 1)...].prefix { $0 != UInt8(ascii: "*") && $0 != UInt8(ascii: "?") }
                guard let end = Self.end(of: literal, in: name, from: position) else { return false }
                position = end
                index += 1 + literal.count
            case UInt8(ascii: "?"):
                position += 1
                index += 1
            case UInt8(ascii: "[") where byte(at: index + 1) == UInt8(ascii: "["):
                index += 1
            case UInt8(ascii: "["):
                guard let next = endOfSet(at: index + 1, containing: Self.byte(of: name, at: position)) else {
                    return false
                }
                position += 1
                index = next
            default:
                guard pattern[index] == Self.byte(of: name, at: position) else { return false }
                position += 1
                index += 1
            }
        }
        return true
    }

    /// Returns the position after the first occurrence of `literal`.
    ///
    /// - Parameters:
    ///   - literal: The bytes to find. Nothing is found at once.
    ///   - name: The bytes to search.
    ///   - start: Where the search begins, which can be past the end.
    /// - Returns: The position after the match, or `nil` when there is none.
    private static func end(of literal: ArraySlice<UInt8>, in name: [UInt8], from start: Int) -> Int? {
        if literal.isEmpty { return start }
        var candidate = start
        while candidate + literal.count <= name.count {
            if name[candidate..<(candidate + literal.count)] == literal { return candidate + literal.count }
            candidate += 1
        }
        return nil
    }

    /// Returns the position after a set if the set holds a byte.
    ///
    /// A `]` ends the set unless another follows it, so `[]]` holds a bracket.
    ///
    /// - Parameters:
    ///   - start: The position after the opening bracket.
    ///   - member: The name's byte, in upper case.
    /// - Returns: The position after the closing bracket, or `nil` when the set doesn't hold `member`.
    private func endOfSet(at start: Int, containing member: UInt8) -> Int? {
        let close = UInt8(ascii: "]")
        var index = start
        var isFound = false
        while index < pattern.count, !isFound {
            if pattern[index] == close, byte(at: index + 1) != close { break }
            let upper = byte(at: index + 2)
            if byte(at: index + 1) == UInt8(ascii: "-"), upper != 0, upper != close || byte(at: index + 3) == close {
                let value = Int8(bitPattern: member)
                isFound = value >= Int8(bitPattern: pattern[index]) && value <= Int8(bitPattern: upper)
                index += 3
            } else {
                isFound = pattern[index] == member
                index += 1
            }
        }
        guard isFound else { return nil }
        while index < pattern.count, pattern[index] != close || byte(at: index + 1) == close { index += 1 }
        return index + 1
    }

    /// Returns a byte of the pattern, or zero past its end.
    ///
    /// - Parameter index: The byte's position.
    /// - Returns: The byte, in upper case.
    private func byte(at index: Int) -> UInt8 { Self.byte(of: pattern, at: index) }

    /// Returns a byte, or the terminating zero C text would have past its end.
    ///
    /// - Parameters:
    ///   - bytes: The text.
    ///   - index: The byte's position, zero or more.
    /// - Returns: The byte.
    private static func byte(of bytes: [UInt8], at index: Int) -> UInt8 {
        index < bytes.count ? bytes[index] : 0
    }
}
