// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// Conversions and comparisons for the game's 8-bit text.
///
/// The game stores text as bytes, not Unicode. The port holds such text in a `String` whose every Unicode
/// scalar, U+0000 to U+00FF, stands for one byte, so no byte is lost and lengths match id's. Work on
/// ``gameBytes``, never on characters: a carriage return and line feed are one `Character` but two bytes.
extension String {
    /// Creates text with one scalar for each byte.
    ///
    /// ```swift
    /// String(gameBytes: [0x63, 0xE9])  // "cé"
    /// ```
    ///
    /// - Parameter bytes: The game's bytes.
    public init(gameBytes bytes: some Sequence<UInt8>) {
        var scalars = String.UnicodeScalarView()
        for byte in bytes { scalars.append(Unicode.Scalar(byte)) }
        self.init(scalars)
    }

    /// The text as the game stores it, one byte for each scalar.
    ///
    /// A scalar above U+00FF, which the game can't hold, becomes `?`.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var gameBytes: [UInt8] {
        unicodeScalars.map { UInt8(exactly: $0.value) ?? UInt8(ascii: "?") }
    }

    /// Returns the order of two texts with ASCII letters compared as upper case (`Q_stricmp`, `q_shared.c`).
    ///
    /// Bytes of 0x80 or more sort before all others, because id's `char` is signed.
    ///
    /// ```swift
    /// "ABC".compareIgnoringCase("abc")  // .orderedSame
    /// ```
    ///
    /// - Parameter other: The text to compare with.
    /// - Returns: The position of this text relative to `other`.
    public func compareIgnoringCase(_ other: String) -> ComparisonResult {
        let left = gameBytes.map { Int8(bitPattern: $0.uppercasedASCII) }
        let right = other.gameBytes.map { Int8(bitPattern: $0.uppercasedASCII) }
        for (first, second) in zip(left, right) where first != second {
            return first < second ? .orderedAscending : .orderedDescending
        }
        if left.count == right.count { return .orderedSame }
        // The shorter text ends in a zero, which is compared with the longer one's next byte.
        return left.count < right.count
            ? (0 < right[left.count] ? .orderedAscending : .orderedDescending)
            : (left[right.count] < 0 ? .orderedAscending : .orderedDescending)
    }

    /// Returns `true` if two texts differ at most in the case of ASCII letters; otherwise, `false`.
    ///
    /// ```swift
    /// "com_MaxFPS".matchesIgnoringCase("com_maxfps")  // true
    /// ```
    ///
    /// - Parameter other: The text to compare with.
    /// - Returns: `true` if the texts match; otherwise, `false`.
    public func matchesIgnoringCase(_ other: String) -> Bool {
        compareIgnoringCase(other) == .orderedSame
    }

    /// The text with ASCII letters in lower case, for use as a case-insensitive key.
    ///
    /// Other letters are left alone, unlike `lowercased()`, which could merge names the game keeps apart.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var lowercasedASCII: String {
        String(gameBytes: gameBytes.map(\.lowercasedASCII))
    }
}

extension UInt8 {
    /// The byte, or its upper-case form if it is an ASCII lower-case letter.
    public var uppercasedASCII: UInt8 {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(self) ? self - 32 : self
    }

    /// The byte, or its lower-case form if it is an ASCII upper-case letter.
    public var lowercasedASCII: UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self) ? self + 32 : self
    }

    /// A Boolean value that indicates whether id's parsers skip the byte between words.
    ///
    /// They test `c <= ' '` with a signed `char`, so control characters, the space and every byte of 0x80 or
    /// more count.
    public var isGameWhitespace: Bool { Int8(bitPattern: self) <= 32 }
}
