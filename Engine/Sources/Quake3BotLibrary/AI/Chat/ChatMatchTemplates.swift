// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`bot_matchpiece_t`, `bot_matchstring_t`, `bot_matchtemplate_t`,
// `BotLoadMatchPieces`, `BotLoadMatchTemplates`)

import Quake3Foundation

/// A piece of a match template: a variable that takes the text between its neighbours, or texts one of which must
/// come next (`bot_matchpiece_t`).
enum ChatMatchPiece: Sendable, Equatable {
    /// A variable, from 0 to 7 (`MT_VARIABLE`).
    case variable(Int)

    /// Texts, in the file's order, one of which must come next; an empty one matches nothing at all (`MT_STRING`).
    case strings([[UInt8]])
}

/// A pattern of texts and variables a console message is matched against, and the kind it gives the message
/// (`bot_matchtemplate_t`).
struct ChatMatchTemplate: Sendable, Equatable {
    /// The contexts the template applies in, a bit for each (`MTCONTEXT_*` in `match.h`).
    var context: UInt32

    /// The kind of message it matches (`MSG_*` in `match.h`).
    var type: Int32

    /// The finer kind (`ST_*` in `match.h`).
    var subtype: Int32

    /// The pieces in the file's order.
    var pieces: [ChatMatchPiece]
}

/// The reading of match templates (`match.c`) and of the match keys of reply chats, which share their pieces.
enum ChatMatchReader {
    /// The number of match variables (`MAX_MATCHVARIABLES`).
    static let variableCount = 8

    /// Returns the templates of a match file, or `nil` after a mistake, which the precompiler reports
    /// (`BotLoadMatchTemplates`).
    ///
    /// The file is a list of `<context> { pieces = (type, subtype); ... }` blocks.
    ///
    /// ```swift
    /// guard var source = precompiler.loadSource("match.c") else { return }
    /// let templates = ChatMatchReader.readTemplates(from: &source)
    /// ```
    ///
    /// - Parameter source: The file, read to its end.
    /// - Returns: The templates in the file's order, or `nil`.
    static func readTemplates(from source: inout PrecompilerSource) -> [ChatMatchTemplate]? {
        var templates: [ChatMatchTemplate] = []
        var token = ScriptToken()
        let integer = NumberFlags.integer.rawValue
        while source.readToken(into: &token) {
            guard token.kind == .number, token.numberFlags.contains(.integer) else {
                source.error("expected integer, found \(token.text)\n")
                return nil
            }
            let context = token.integerValue
            guard source.expectToken("{") else { return nil }
            while source.readToken(into: &token) {
                if token.text == "}" { break }
                source.unreadLastToken()
                guard let pieces = readPieces(until: "=", from: &source),
                    source.expectToken("("), source.expectToken(of: .number, subtype: integer, into: &token)
                else { return nil }
                let type = Int32(bitPattern: token.integerValue)
                guard source.expectToken(","), source.expectToken(of: .number, subtype: integer, into: &token)
                else { return nil }
                let subtype = Int32(bitPattern: token.integerValue)
                guard source.expectToken(")"), source.expectToken(";") else { return nil }
                templates.append(ChatMatchTemplate(context: context, type: type, subtype: subtype, pieces: pieces))
            }
        }
        return templates
    }

    /// Returns the pieces of a template up to a closing token, or `nil` after a mistake or when there are none
    /// (`BotLoadMatchPieces`).
    ///
    /// Pieces are joined by commas: a variable's number, or texts joined by `|`. Two variables may not be next to
    /// each other, nor on either side of texts one of which is empty, because the first would get no length.
    ///
    /// - Parameters:
    ///   - end: The token after the last piece, `=` for a template and `)` for a reply chat's key.
    ///   - source: The file.
    /// - Returns: The pieces in the file's order.
    static func readPieces(until end: String, from source: inout PrecompilerSource) -> [ChatMatchPiece]? {
        var pieces: [ChatMatchPiece] = []
        var lastWasVariable = false
        var token = ScriptToken()
        while source.readToken(into: &token) {
            if token.kind == .number && token.numberFlags.contains(.integer) {
                guard token.integerValue < UInt32(variableCount) else {
                    source.error("can't have more than \(variableCount) match variables\n")
                    return nil
                }
                guard !lastWasVariable else {
                    source.error("not allowed to have adjacent variables\n")
                    return nil
                }
                lastWasVariable = true
                pieces.append(.variable(Int(token.integerValue)))
            } else if token.kind == .string {
                var strings: [[UInt8]] = []
                var hasEmpty = false
                repeat {
                    if !strings.isEmpty {
                        guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
                    }
                    let text = token.text.withoutDoubleQuotes.gameBytes
                    if text.isEmpty { hasEmpty = true }
                    strings.append(text)
                } while source.checkToken("|")
                pieces.append(.strings(strings))
                if !hasEmpty { lastWasVariable = false }
            } else {
                source.error("invalid token \(token.text)\n")
                return nil
            }
            if source.checkToken(end) { break }
            guard source.expectToken(",") else { return nil }
        }
        return pieces.isEmpty ? nil : pieces
    }
}
