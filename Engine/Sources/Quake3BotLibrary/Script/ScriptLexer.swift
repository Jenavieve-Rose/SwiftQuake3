// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.c (`script_t`, `LoadScriptFile`, `LoadScriptMemory`, `PS_ReadToken`,
// `PS_ReadWhiteSpace`, `ResetScript`)

import Quake3Foundation

/// The bot library's script reader: one script's bytes cut into tokens (`script_t`, `l_script.c`).
///
/// It reads C-like text: names, numbers in four bases, strings and literals with C's escapes, `//` and `/* */`
/// comments, and id's 52 punctuation marks. ``PrecompilerSource`` keeps a stack of these, one for each file
/// included; the entity text of a map is read with one alone. The reader works as id's did, quirks included:
///
/// - A byte from 0x80 up is white space outside strings, because id's `char` is signed.
/// - A script read from a file is first compressed (`COM_Compress`), but its end stays where the file's end was,
///   so ``isAtEnd`` is `false` at its last byte unless compressing removed nothing.
/// - Two strings with only white space between them are one string, unless ``ScriptFlags/noStringWhitespace``.
///
/// Errors and warnings go to ``messages``, in order.
///
/// ```swift
/// var lexer = ScriptLexer(memory: Array(entityText.utf8), name: "entities")
/// lexer.flags = [.noStringWhitespace, .noStringEscapes]
/// var token = ScriptToken()
/// while lexer.readToken(into: &token) { handle(token) }
/// ```
public struct ScriptLexer: Sendable {
    /// The script's name, as errors give it (`filename`): a file's path below the base folder, or the name given
    /// for text in memory.
    public var name: String

    /// The script's bytes, with a zero after them (`buffer`).
    var bytes: [UInt8]

    /// Where the script ends (`end_p`): its length before any compression.
    let end: Int

    /// Where the next token starts to be looked for (`script_p`).
    var position = 0

    /// Where the last token started to be looked for (`lastscript_p`).
    var lastPosition = 0

    /// The line the reader is on, from 1 (`line`).
    public internal(set) var line: Int32 = 1

    /// The line the reader was on before it read the last token (`lastline`).
    var lastLine: Int32 = 1

    /// A Boolean value that indicates whether ``lastToken`` is read again next (`tokenavailable`).
    var isTokenAvailable = false

    /// The last token read (`token`), which ``unreadLastToken()`` gives again.
    public internal(set) var lastToken = ScriptToken()

    /// How the script is read (`flags`).
    public var flags: ScriptFlags = []

    /// The errors and warnings so far, oldest first.
    public internal(set) var messages: [ScriptMessage] = []

    /// Creates a reader of text in memory (`LoadScriptMemory`).
    ///
    /// The text is read as it is, without compression.
    ///
    /// ```swift
    /// var lexer = ScriptLexer(memory: Array("{ \"classname\" \"worldspawn\" }".utf8), name: "entities")
    /// ```
    ///
    /// - Parameters:
    ///   - memory: The text's bytes; the script ends at the first zero or at the end.
    ///   - name: The name errors give the script, at most 1,023 bytes.
    public init(memory: [UInt8], name: String) {
        self.name = name
        bytes = memory + [0]
        end = memory.count
    }

    /// Creates a reader of a file's contents (`LoadScriptFile`).
    ///
    /// The contents lose their comments and repeated white space first (`COM_Compress`, `q_shared.c`), which also
    /// joins lines, as id's did.
    ///
    /// ```swift
    /// guard let contents = files.scriptContents(of: "botfiles/items.c") else { return }
    /// var lexer = ScriptLexer(file: contents, name: "items.c")
    /// ```
    ///
    /// - Parameters:
    ///   - file: The file's bytes.
    ///   - name: The path the script was asked for, below the base folder, which errors give.
    public init(file: [UInt8], name: String) {
        self.name = name
        bytes = ScriptCompression.compressed(file) + [0]
        end = file.count
    }

    /// A Boolean value that indicates whether the reader is at the script's end (`EndOfScript`).
    public var isAtEnd: Bool { position >= end }

    /// The number of line breaks the last token crossed (`NumLinesCrossed`).
    public var linesCrossed: Int32 { line - lastLine }

    /// Returns the byte at an offset, or zero past the script's bytes.
    ///
    /// - Parameter offset: The offset from the script's start.
    /// - Returns: The byte.
    func byte(at offset: Int) -> UInt8 { offset < bytes.count ? bytes[offset] : 0 }

    /// The byte the reader is at (`*script_p`).
    var current: UInt8 { byte(at: position) }

    /// Returns `true` if a byte is white space to id's reader, which compared it as a signed `char`; otherwise,
    /// `false`.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: `true` for zero to 0x20 and for 0x80 up.
    static func isWhitespace(_ byte: UInt8) -> Bool { byte <= 0x20 || byte >= 0x80 }

    /// Returns and removes the messages so far.
    ///
    /// - Returns: The messages, oldest first.
    public mutating func takeMessages() -> [ScriptMessage] {
        defer { messages = [] }
        return messages
    }

    /// Records an error unless the flags silence errors (`ScriptError`).
    ///
    /// - Parameter text: The error, without the file and line.
    mutating func error(_ text: String) {
        guard !flags.contains(.noErrors) else { return }
        messages.append(ScriptMessage(kind: .error, text: "file \(name), line \(line): \(text)\n"))
    }

    /// Records a warning unless the flags silence warnings (`ScriptWarning`).
    ///
    /// - Parameter text: The warning, without the file and line.
    mutating func warning(_ text: String) {
        guard !flags.contains(.noWarnings) else { return }
        messages.append(ScriptMessage(kind: .warning, text: "file \(name), line \(line): \(text)\n"))
    }

    /// Goes back to the start of the script (`ResetScript`).
    public mutating func reset() {
        position = 0
        lastPosition = 0
        isTokenAvailable = false
        line = 1
        lastLine = 1
        lastToken = ScriptToken()
    }

    /// Steps over white space and comments, counting line breaks (`PS_ReadWhiteSpace`).
    ///
    /// - Returns: `true` if a token follows; `false` at the script's end, or inside a comment that the end cuts off.
    mutating func readWhitespace() -> Bool {
        while true {
            while Self.isWhitespace(current) {
                if current == 0 { return false }
                if current == UInt8(ascii: "\n") { line += 1 }
                position += 1
            }
            guard current == UInt8(ascii: "/") else { break }
            if byte(at: position + 1) == UInt8(ascii: "/") {
                position += 1
                repeat {
                    position += 1
                    if current == 0 { return false }
                } while current != UInt8(ascii: "\n")
                line += 1
                position += 1
                if current == 0 { return false }
            } else if byte(at: position + 1) == UInt8(ascii: "*") {
                position += 1
                repeat {
                    position += 1
                    if current == 0 { return false }
                    if current == UInt8(ascii: "\n") { line += 1 }
                } while !(current == UInt8(ascii: "*") && byte(at: position + 1) == UInt8(ascii: "/"))
                position += 1
                if current == 0 { return false }
                position += 1
                if current == 0 { return false }
            } else {
                break
            }
        }
        return true
    }

    /// Reads the next token (`PS_ReadToken`).
    ///
    /// After ``unreadLastToken()`` the last token comes again. Otherwise `token` is cleared first, and on a
    /// failure keeps what was read of the bad token, as id's did.
    ///
    /// ```swift
    /// var token = ScriptToken()
    /// guard lexer.readToken(into: &token), token.kind == .string else { return }
    /// ```
    ///
    /// - Parameter token: Where the token goes.
    /// - Returns: `true` if a token was read; `false` at the end or after an error.
    @discardableResult
    public mutating func readToken(into token: inout ScriptToken) -> Bool {
        if isTokenAvailable {
            isTokenAvailable = false
            token = lastToken
            return true
        }
        lastPosition = position
        lastLine = line
        token = ScriptToken()
        guard readWhitespace() else { return false }
        token.whitespaceLength = position - lastPosition
        token.line = line
        token.linesCrossed = line - lastLine
        let first = current
        let isDigit = { (byte: UInt8) in (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) }
        if first == UInt8(ascii: "\"") || first == UInt8(ascii: "'") {
            guard readString(into: &token, quote: first) else { return false }
        } else if isDigit(first) || (first == UInt8(ascii: ".") && isDigit(byte(at: position + 1))) {
            guard readNumber(into: &token) else { return false }
        } else if flags.contains(.primitive) {
            return readPrimitive(into: &token)
        } else if Self.isNameStart(first) {
            guard readName(into: &token) else { return false }
        } else if !readPunctuation(into: &token) {
            error("can't read token")
            return false
        }
        lastToken = token
        return true
    }

    /// Returns `true` if a byte can start a name: a letter or an underscore; otherwise, `false`.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether a name starts with it.
    static func isNameStart(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || byte == UInt8(ascii: "_")
    }
}
