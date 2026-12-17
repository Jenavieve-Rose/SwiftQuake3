// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotLoadSynonyms`, `BotLoadChatMessage`)

import Quake3Foundation

extension ChatSynonyms {
    /// Returns the synonym lists of a file, or `nil` after a mistake, which the precompiler reports
    /// (one pass of `BotLoadSynonyms`).
    ///
    /// The file is a list of `<context> { ... }` blocks, which nest up to 31 deep and whose contexts add up, holding
    /// lists `[("word", weight), ("other word", weight), ...]` of at least two words. Anything else at the top of a
    /// block that is neither a number nor punctuation is skipped without a message, as id's reader skips it.
    ///
    /// ```swift
    /// guard var source = precompiler.loadSource("syn.c") else { return }
    /// let synonyms = ChatSynonyms.read(from: &source)
    /// ```
    ///
    /// - Parameter source: The file, read to its end.
    /// - Returns: The lists, or `nil`.
    static func read(from source: inout PrecompilerSource) -> ChatSynonyms? {
        var token = ScriptToken()
        var context: UInt32 = 0
        var contexts = [UInt32](repeating: 0, count: 32)
        var level = 0
        var lists: [ChatSynonymList] = []
        while source.readToken(into: &token) {
            if token.kind == .number {
                context |= token.integerValue
                contexts[level] = token.integerValue
                level += 1
                if level >= 32 {
                    source.error("more than 32 context levels")
                    return nil
                }
                guard source.expectToken("{") else { return nil }
            } else if token.kind == .punctuation {
                if token.text == "}" {
                    level -= 1
                    if level < 0 {
                        source.error("too many }")
                        return nil
                    }
                    context &= ~contexts[level]
                } else if token.text == "[" {
                    guard let list = readList(context: context, from: &source) else { return nil }
                    lists.append(list)
                } else {
                    source.error("unexpected \(token.text)")
                    return nil
                }
            }
        }
        if level > 0 {
            // id reports this after it freed the source, so the file and line are those it had at the end.
            source.error("missing }")
            return nil
        }
        return ChatSynonyms(lists: lists)
    }

    /// Reads one synonym list after its `[`.
    ///
    /// - Parameters:
    ///   - context: The contexts of the blocks the list is in.
    ///   - source: The file.
    /// - Returns: The list, or `nil` after a mistake.
    private static func readList(context: UInt32, from source: inout PrecompilerSource) -> ChatSynonymList? {
        var list = ChatSynonymList(context: context, totalWeight: 0, synonyms: [])
        var token = ScriptToken()
        while true {
            guard source.expectToken("("), source.expectToken(of: .string, subtype: 0, into: &token) else {
                return nil
            }
            let text = token.text.withoutDoubleQuotes.gameBytes
            if text.isEmpty {
                source.error("empty string")
                return nil
            }
            guard source.expectToken(","), source.expectToken(of: .number, subtype: 0, into: &token),
                source.expectToken(")")
            else { return nil }
            let weight = Float(token.floatValue)
            list.synonyms.append(ChatSynonym(text: text, weight: weight))
            list.totalWeight += weight
            if source.checkToken("]") { break }
            guard source.expectToken(",") else { return nil }
        }
        guard list.synonyms.count >= 2 else {
            source.error("synonym must have at least two entries\n")
            return nil
        }
        return list
    }
}

/// The reader of the chat lines that random-string, reply-chat and chat files hold (`BotLoadChatMessage`).
enum ChatLineReader {
    /// The longest chat line in bytes, with its zero byte (`MAX_MESSAGE_SIZE`).
    static let capacity = 256

    /// Returns one chat line, read up to its `;`, or `nil` after a mistake (`BotLoadChatMessage`).
    ///
    /// A line is pieces joined by commas: strings, which are added as they are; integers, which become the escape
    /// `\u{1}v<number>\u{1}` for a match variable; and names, which become `\u{1}r<name>\u{1}` for a random string.
    ///
    /// ```swift
    /// guard let line = ChatLineReader.read(from: &source) else { return nil }
    /// ```
    ///
    /// - Parameter source: The file, before the line's first piece.
    /// - Returns: The line's bytes.
    static func read(from source: inout PrecompilerSource) -> [UInt8]? {
        var line: [UInt8] = []
        var token = ScriptToken()
        while true {
            guard source.expectAnyToken(into: &token) else { return nil }
            if token.kind == .string {
                let text = token.text.withoutDoubleQuotes.gameBytes
                guard line.count + text.count + 1 <= capacity else {
                    source.error("chat message too long\n")
                    return nil
                }
                line += text
            } else if token.kind == .number && token.numberFlags.contains(.integer) {
                guard line.count + 7 <= capacity else {
                    source.error("chat message too long\n")
                    return nil
                }
                // id prints the value with `%ld`, the signed form of the token's unsigned long.
                line += [ChatText.escape, UInt8(ascii: "v")] + "\(Int32(bitPattern: token.integerValue))".gameBytes
                line.append(ChatText.escape)
            } else if token.kind == .name {
                guard line.count + 7 <= capacity else {
                    source.error("chat message too long\n")
                    return nil
                }
                line += [ChatText.escape, UInt8(ascii: "r")] + token.text.gameBytes + [ChatText.escape]
            } else {
                source.error("unknown message component \(token.text)\n")
                return nil
            }
            if source.checkToken(";") { break }
            guard source.expectToken(",") else { return nil }
        }
        return line
    }
}
