// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.h (`SCFL_*`), botlib/l_script.c (`ScriptError`, `ScriptWarning`),
// botlib/l_precomp.c (`SourceError`, `SourceWarning`), server/sv_bot.c (`BotImport_Print`)

/// A message the bot library's script reader or precompiler gives, for the console.
///
/// id's reader printed through the library's `Print` import as it went (`ScriptError`, `SourceWarning`). The port
/// collects the messages instead, in order, and whoever reads the script prints them: ``ScriptLexer/messages`` and
/// ``PrecompilerSource/messages`` hold them until taken.
///
/// ```swift
/// for message in source.takeMessages() { console.print(message.consoleText) }
/// ```
public struct ScriptMessage: Sendable, Equatable {
    /// How serious the message is: ``BotPrintKind/error`` or ``BotPrintKind/warning`` for the reader's own.
    public var kind: BotPrintKind

    /// The message without its prefix, as id formats it: `file <name>, line <n>: <text>` and a line break.
    public var text: String

    /// Creates a message.
    ///
    /// - Parameters:
    ///   - kind: How serious it is.
    ///   - text: Its text, with one scalar per byte.
    public init(kind: BotPrintKind, text: String) {
        self.kind = kind
        self.text = text
    }

    /// The text the server prints for the message: the kind's prefix, then the text (`BotImport_Print`).
    public var consoleText: String { kind.consolePrefix + text }
}

extension BotPrintKind {
    /// The text the server puts before a message of this kind (`BotImport_Print`, `sv_bot.c`).
    ///
    /// None for a message; `^3Warning: `, `^1Error: `, `^1Fatal: ` and `^1Exit: ` for the others, in the game's
    /// colour codes.
    public var consolePrefix: String {
        switch self {
        case .message: ""
        case .warning: "^3Warning: "
        case .error: "^1Error: "
        case .fatal: "^1Fatal: "
        case .exit: "^1Exit: "
        }
    }
}

/// How a script is read (`SCFL_*`, `l_script.h`).
///
/// ```swift
/// lexer.flags = [.noStringWhitespace, .noStringEscapes]
/// ```
public struct ScriptFlags: OptionSet, Sendable, Hashable {
    /// The flags as id's script holds them.
    public let rawValue: Int32

    /// Creates flags from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Errors are not reported (`SCFL_NOERRORS`).
    public static let noErrors = ScriptFlags(rawValue: 0x0001)

    /// Warnings are not reported (`SCFL_NOWARNINGS`).
    public static let noWarnings = ScriptFlags(rawValue: 0x0002)

    /// Two strings with white space between them stay two strings (`SCFL_NOSTRINGWHITESPACES`).
    public static let noStringWhitespace = ScriptFlags(rawValue: 0x0004)

    /// A backslash in a string is an ordinary character (`SCFL_NOSTRINGESCAPECHARS`).
    public static let noStringEscapes = ScriptFlags(rawValue: 0x0008)

    /// Anything up to white space or a semicolon is one token, unless it starts a string or number
    /// (`SCFL_PRIMITIVE`).
    public static let primitive = ScriptFlags(rawValue: 0x0010)

    /// Defined by id but read by nothing (`SCFL_NOBINARYNUMBERS`).
    public static let noBinaryNumbers = ScriptFlags(rawValue: 0x0020)

    /// Defined by id but read by nothing (`SCFL_NONUMBERVALUES`).
    public static let noNumberValues = ScriptFlags(rawValue: 0x0040)
}
