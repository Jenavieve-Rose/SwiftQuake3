// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.h (`token_t`, `TT_*`)

/// A word read from a script by the bot library's reader (`token_t`, `l_script.h`).
///
/// ``ScriptLexer`` makes tokens from a script's bytes, and ``PrecompilerSource`` passes them on after its directives
/// and macros. A token keeps id's text, kind and subtype, the values of a number, the line it was found on, and how
/// much white space came before it, which the precompiler reads to tell `#define F(x)` from `#define F (x)`.
///
/// The meaning of ``subtype`` depends on ``kind``: the length of a string or name, the code of a literal's character,
/// ``NumberFlags`` for a number, and the ``Punctuation`` number for a punctuation mark.
///
/// ```swift
/// var lexer = ScriptLexer(memory: Array("speed 320".utf8), name: "example")
/// var token = ScriptToken()
/// while lexer.readToken(into: &token) { print(token.text, token.kind) }
/// ```
public struct ScriptToken: Sendable, Equatable {
    /// The longest text a token holds, counting its zero (`MAX_TOKEN`, `l_script.h`).
    public static let maximumLength = 1024

    /// The token's text, one scalar per byte: a string or literal keeps its quotes.
    public var text = ""

    /// What kind of word the token is (`type`).
    public var kind = ScriptTokenKind.none

    /// What the kind's subtype holds: a length, a character code, ``NumberFlags`` or a ``Punctuation`` number.
    public var subtype: Int32 = 0

    /// A number's value as a whole number (`intvalue`), 32 bits as in id's Windows build, where `unsigned long` had
    /// 32.
    public var integerValue: UInt32 = 0

    /// A number's value as a floating-point number (`floatvalue`): a `long double`, which is a `double` on the
    /// machines id built for.
    public var floatValue: Double = 0

    /// The number of bytes of white space and comments before the token (`endwhitespace_p - whitespace_p`).
    ///
    /// Zero for a token that the precompiler made or copied into a macro, whose white space id cleared.
    public var whitespaceLength = 0

    /// The script line the token is on (`line`).
    public var line: Int32 = 0

    /// The number of line breaks in the white space before the token (`linescrossed`).
    public var linesCrossed: Int32 = 0

    /// Creates a token with no text, kind or values, as id's reader clears one before it reads.
    public init() {}

    /// The number's flags, for a token of kind ``ScriptTokenKind/number``.
    public var numberFlags: NumberFlags { NumberFlags(rawValue: subtype) }

    /// The punctuation mark, for a token of kind ``ScriptTokenKind/punctuation``; otherwise, `nil`.
    public var punctuation: Punctuation? { kind == .punctuation ? Punctuation(rawValue: subtype) : nil }

    /// A Boolean value that indicates whether white space came before the token (`PC_WhiteSpaceBeforeToken`).
    public var hasWhitespaceBefore: Bool { whitespaceLength > 0 }
}

/// The kind of a ``ScriptToken`` (`TT_*`, `l_script.h`).
public enum ScriptTokenKind: Int32, Sendable, CaseIterable {
    /// No kind: a token cleared before reading, or one the primitive reader made (`SCFL_PRIMITIVE`).
    case none = 0

    /// Text in double quotes, quotes included (`TT_STRING`).
    case string = 1

    /// Text in single quotes, quotes included (`TT_LITERAL`).
    case literal = 2

    /// A number (`TT_NUMBER`).
    case number = 3

    /// A name: a letter or underscore followed by letters, digits and underscores (`TT_NAME`).
    case name = 4

    /// A punctuation mark (`TT_PUNCTUATION`).
    case punctuation = 5
}

/// What a number token is, the subtype of a token of kind ``ScriptTokenKind/number`` (`TT_DECIMAL` …, `l_script.h`).
///
/// A number is one of decimal, hexadecimal, octal or binary, an integer or a float, and may be marked long or
/// unsigned by an `l`, `L`, `u` or `U` after it.
public struct NumberFlags: OptionSet, Sendable, Hashable {
    /// The flags as id's subtype holds them.
    public let rawValue: Int32

    /// Creates flags from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// A decimal number (`TT_DECIMAL`).
    public static let decimal = NumberFlags(rawValue: 0x0008)

    /// A hexadecimal number, written `0x…` (`TT_HEX`).
    public static let hexadecimal = NumberFlags(rawValue: 0x0100)

    /// An octal number, written with a leading zero (`TT_OCTAL`).
    public static let octal = NumberFlags(rawValue: 0x0200)

    /// A binary number, written `0b…` (`TT_BINARY`).
    public static let binary = NumberFlags(rawValue: 0x0400)

    /// A number with a decimal point (`TT_FLOAT`).
    public static let float = NumberFlags(rawValue: 0x0800)

    /// A number without a decimal point (`TT_INTEGER`).
    public static let integer = NumberFlags(rawValue: 0x1000)

    /// A number followed by `l` or `L` (`TT_LONG`).
    public static let long = NumberFlags(rawValue: 0x2000)

    /// A number followed by `u` or `U` (`TT_UNSIGNED`).
    public static let unsigned = NumberFlags(rawValue: 0x4000)
}
