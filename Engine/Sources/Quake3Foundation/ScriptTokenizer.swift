// SPDX-License-Identifier: GPL-2.0-or-later

/// A reader of the words in the game's scripts: shaders, arena files, menus and entity text.
///
/// Words are separated by whitespace, `//` and `/* */` comments are skipped, and quoted text is one word
/// without its quotes. It is `COM_ParseExt` and its helpers (`q_shared.c`) with id's static buffers made into
/// state of its own, so any number can run at once. Unlike the command tokenizer, a comment or quote in the
/// middle of a word is part of the word.
///
/// ```swift
/// var tokenizer = ScriptTokenizer("{ map $lightmap // comment\n}")
/// while let word = tokenizer.next() { print(word) }  // {  map  $lightmap  }
/// ```
public struct ScriptTokenizer: Sendable {
    /// The length in bytes that a word without quotes must stay under to be kept (`MAX_TOKEN_CHARS`,
    /// `q_shared.h`).
    public static let maximumTokenLength = 1024

    /// The script, up to its first zero byte.
    private let bytes: [UInt8]

    /// The number of line breaks counted so far (`com_lines`).
    ///
    /// It is id's count, not an exact line number. A break straight after a word is counted twice, and breaks
    /// inside quotes and comments are not counted.
    public private(set) var line = 0

    /// The position of the next byte to read, or `nil` once a search for a word has met the end.
    public private(set) var offset: Int? = 0

    /// Creates a tokenizer at the start of a script.
    ///
    /// - Parameter bytes: The script. A zero byte ends it.
    public init(bytes: [UInt8]) {
        self.bytes = Array(bytes.prefix { $0 != 0 })
    }

    /// Creates a tokenizer at the start of a script.
    ///
    /// - Parameter text: The script, as game text.
    public init(_ text: String) {
        self.init(bytes: text.gameBytes)
    }

    /// Returns a tokenizer that reads on from another place of the same script.
    ///
    /// ```swift
    /// var definition = tokenizer.moved(to: start)
    /// ```
    ///
    /// - Parameter offset: The position of the next byte to read. One past the end means the end.
    /// - Returns: The tokenizer, which shares the script and goes on counting lines from this one's count.
    public func moved(to offset: Int) -> ScriptTokenizer {
        var tokenizer = self
        tokenizer.offset = min(max(offset, 0), bytes.count)
        return tokenizer
    }

    /// A Boolean value that indicates whether a search for a word has met the end of the script.
    public var isAtEnd: Bool { offset == nil }

    /// Returns the next word (`COM_ParseExt`).
    ///
    /// id returns an empty string in every case where there is no word. Use `?? ""` where that is wanted.
    ///
    /// ```swift
    /// let parameter = tokenizer.next(allowingLineBreaks: false)
    /// ```
    ///
    /// - Parameter allowingLineBreaks: `false` to look only on the current line. A search that crosses a line
    ///   break leaves the tokenizer at the next line's first word.
    /// - Returns: The word, or `nil` at the end of the script or of the line. Quoted text is cut to
    ///   ``maximumTokenLength`` bytes, and a longer word without quotes is returned empty.
    public mutating func next(allowingLineBreaks: Bool = true) -> String? {
        let startLine = line
        while let start = skipWhitespace() {
            if line != startLine, !allowingLineBreaks { return nil }
            if byte(at: start) == UInt8(ascii: "/"), byte(at: start + 1) == UInt8(ascii: "/") {
                offset = bytes[start...].firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
            } else if byte(at: start) == UInt8(ascii: "/"), byte(at: start + 1) == UInt8(ascii: "*") {
                offset = endOfBlockComment(from: start + 2)
            } else if byte(at: start) == UInt8(ascii: "\"") {
                return quotedWord(from: start + 1)
            } else {
                return word(from: start)
            }
        }
        return nil
    }

    /// Reads a word that has to be there (`COM_MatchToken`).
    ///
    /// ```swift
    /// try tokenizer.expect("(")
    /// ```
    ///
    /// - Parameter token: The word that must come next.
    /// - Throws: ``EngineError/drop(_:)`` when another word, or nothing, comes next.
    public mutating func expect(_ token: String) throws(EngineError) {
        let found = next() ?? ""
        guard found == token else { throw .drop("MatchToken: \(found) != \(token)") }
    }

    /// Skips a section in braces, with the sections inside it (`SkipBracedSection`).
    ///
    /// The next word should be the opening brace. If it is any other word, only that word is skipped.
    ///
    /// ```swift
    /// tokenizer.skipBracedSection()
    /// ```
    public mutating func skipBracedSection() {
        var depth = 0
        repeat {
            switch next() {
            case "{": depth += 1
            case "}": depth -= 1
            default: break
            }
        } while depth != 0 && !isAtEnd
    }

    /// Moves to the start of the next line (`SkipRestOfLine`).
    ///
    /// ```swift
    /// tokenizer.skipRestOfLine()
    /// ```
    public mutating func skipRestOfLine() {
        guard let start = offset else { return }
        if let lineBreak = bytes[start...].firstIndex(of: UInt8(ascii: "\n")) {
            line += 1
            offset = lineBreak + 1
        } else {
            offset = bytes.count
        }
    }

    /// Moves to the next byte that is not whitespace, and counts the line breaks passed.
    ///
    /// - Returns: The new position, or `nil` at the end of the script.
    private mutating func skipWhitespace() -> Int? {
        guard var index = offset else { return nil }
        while index < bytes.count, bytes[index].isGameWhitespace {
            if bytes[index] == UInt8(ascii: "\n") { line += 1 }
            index += 1
        }
        offset = index < bytes.count ? index : nil
        return offset
    }

    /// Returns the position after a block comment.
    ///
    /// - Parameter start: The position after the comment's opening.
    /// - Returns: The position after `*/`, or the script's end when the comment is never closed.
    private func endOfBlockComment(from start: Int) -> Int {
        var index = start
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "*"), byte(at: index + 1) == UInt8(ascii: "/") { return index + 2 }
            index += 1
        }
        return bytes.count
    }

    /// Reads quoted text.
    ///
    /// - Parameter start: The position after the opening quote.
    /// - Returns: The text up to the closing quote or the script's end.
    private mutating func quotedWord(from start: Int) -> String {
        let end = bytes[start...].firstIndex(of: UInt8(ascii: "\"")) ?? bytes.count
        offset = min(end + 1, bytes.count)
        return String(gameBytes: bytes[start..<end].prefix(Self.maximumTokenLength))
    }

    /// Reads a word without quotes.
    ///
    /// - Parameter start: The position of the word's first byte.
    /// - Returns: The word, or an empty string when it is too long.
    private mutating func word(from start: Int) -> String {
        let end = bytes[start...].firstIndex { $0.isGameWhitespace } ?? bytes.count
        // id counts this break here and again when it skips the whitespace after the word.
        if byte(at: end) == UInt8(ascii: "\n") { line += 1 }
        offset = end
        return end - start < Self.maximumTokenLength ? String(gameBytes: bytes[start..<end]) : ""
    }

    /// Returns a byte of the script, or zero past its end.
    ///
    /// - Parameter index: The byte's position, zero or more.
    /// - Returns: The byte.
    private func byte(at index: Int) -> UInt8 {
        index < bytes.count ? bytes[index] : 0
    }
}
