// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`bot_synonym_t`, `bot_synonymlist_t`, `BotReplaceSynonyms`,
// `BotReplaceWeightedSynonyms`, `BotReplaceReplySynonyms`)

import Quake3Foundation

/// One word of a synonym list and how often it is chosen (`bot_synonym_t`).
struct ChatSynonym: Sendable, Equatable {
    /// The word or words, never empty.
    var text: [UInt8]

    /// The word's share of the list's ``ChatSynonymList/totalWeight``.
    var weight: Float
}

/// Words that mean the same in some contexts, the first the one they are all read as (`bot_synonymlist_t`).
struct ChatSynonymList: Sendable, Equatable {
    /// The contexts the list applies in, a bit for each (`CONTEXT_*` in `syn.h`).
    var context: UInt32

    /// The sum of the words' weights, added in the file's order.
    var totalWeight: Float

    /// The words in the file's order, at least two.
    var synonyms: [ChatSynonym]
}

/// The synonym lists of the chat code's synonym file (`syn.c`), and the three ways it uses them.
///
/// The library reads them at the chat code's setup (``read(from:)``). Matching replaces a message's synonyms with
/// each list's first word (``replace(in:context:)``) so templates need only that one; a chat line has its words
/// swapped for one chosen by weight (``replaceWeighted(in:context:random:)``), so a bot doesn't always say the
/// same; and a variable of a reply has its first words read as the list's first (``replaceReply(in:context:)``).
///
/// ```swift
/// var text = Array("hiya there".utf8)
/// synonyms.replace(in: &text, context: 1)
/// ```
public struct ChatSynonyms: Sendable, Equatable {
    /// The lists in the file's order (`synonyms`).
    var lists: [ChatSynonymList] = []

    /// Creates an empty set of lists, as before setup or after a file that couldn't be read.
    public init() {}

    /// Creates a set of lists.
    ///
    /// - Parameter lists: The lists in the file's order.
    init(lists: [ChatSynonymList]) { self.lists = lists }

    /// Replaces every later word of each list that applies in `context` with the list's first
    /// (`BotReplaceSynonyms`).
    ///
    /// - Parameters:
    ///   - buffer: The text, changed in place.
    ///   - context: The contexts, a bit for each.
    func replace(in buffer: inout [UInt8], context: UInt32) {
        for list in lists where list.context & context != 0 {
            for synonym in list.synonyms.dropFirst() {
                ChatText.replaceWords(&buffer, synonym.text, list.synonyms[0].text)
            }
        }
    }

    /// Chooses a word of each list that applies in `context` by weight, and replaces the list's other words with it
    /// (`BotReplaceWeightedSynonyms`).
    ///
    /// Each list that applies takes one number from the library's random numbers, a fraction of its total weight; a
    /// list that draws exactly 0 is left alone.
    ///
    /// - Parameters:
    ///   - buffer: The text, changed in place.
    ///   - context: The contexts, a bit for each.
    ///   - random: The library's random numbers.
    func replaceWeighted(in buffer: inout [UInt8], context: UInt32, random: inout WindowsRandom) {
        for list in lists where list.context & context != 0 {
            let weight = random.nextFraction() * list.totalWeight
            if weight == 0 { continue }
            var sum: Float = 0
            var chosen: Int?
            for (index, synonym) in list.synonyms.enumerated() {
                sum += synonym.weight
                if weight < sum {
                    chosen = index
                    break
                }
            }
            guard let chosen else { continue }
            for (index, synonym) in list.synonyms.enumerated() where index != chosen {
                ChatText.replaceWords(&buffer, synonym.text, list.synonyms[chosen].text)
            }
        }
    }

    /// Replaces a later word of a list that starts any of the text's words with the list's first, at most one for
    /// each word (`BotReplaceReplySynonyms`).
    ///
    /// Bytes up to a space count as white space, those from 0x80 up too, as id's signed `char` compares them.
    ///
    /// - Parameters:
    ///   - buffer: The text, changed in place.
    ///   - context: The contexts, a bit for each.
    func replaceReply(in buffer: inout [UInt8], context: UInt32) {
        let isBlank = { (value: UInt8) in Int8(bitPattern: value) <= 0x20 }
        var cursor = 0
        while ChatText.byte(buffer, cursor) != 0 {
            while ChatText.byte(buffer, cursor) != 0 && isBlank(ChatText.byte(buffer, cursor)) { cursor += 1 }
            if ChatText.byte(buffer, cursor) == 0 { break }
            replaceReplyWord(in: &buffer, at: cursor, context: context)
            while ChatText.byte(buffer, cursor) != 0 && !isBlank(ChatText.byte(buffer, cursor)) { cursor += 1 }
            if ChatText.byte(buffer, cursor) == 0 { break }
        }
    }

    /// Replaces the first later word of a list that stands at `cursor` with the list's first, unless that word is
    /// there already.
    ///
    /// - Parameters:
    ///   - buffer: The text, changed in place.
    ///   - cursor: Where the word starts.
    ///   - context: The contexts, a bit for each.
    private func replaceReplyWord(in buffer: inout [UInt8], at cursor: Int, context: UInt32) {
        for list in lists where list.context & context != 0 {
            let replacement = list.synonyms[0].text
            for synonym in list.synonyms.dropFirst() {
                guard ChatText.containsWord(buffer, from: cursor, synonym.text) == cursor else { continue }
                if ChatText.containsWord(buffer, from: cursor, replacement) == cursor { continue }
                let rest = cursor + synonym.text.count
                ChatText.move(
                    &buffer, to: cursor + replacement.count, from: rest,
                    count: ChatText.length(buffer, from: rest) + 1)
                ChatText.copy(replacement, into: &buffer, at: cursor)
                return
            }
        }
    }
}
