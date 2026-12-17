// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotChooseInitialChatMessage`, `BotReplyChat`)

import Quake3Foundation

/// A reply chosen for a message: which reply chat, which of its lines, and the match its keys made.
struct ChosenReply {
    /// The reply chat's index in ``BotChatSystem/replyChats``.
    var reply: Int

    /// The line's index in the reply chat's lines.
    var line: Int

    /// The match as it was when the reply was chosen.
    var match: ChatMatch
}

extension BotChatSystem {
    /// Returns a line of a kind from a state's chat, marking it as just said (`BotChooseInitialChatMessage`).
    ///
    /// A line said in the last 20 seconds is left out, and one of the others is chosen at random. When all were
    /// said lately, the one said longest ago is given, without a random number and without marking it; as in id's
    /// code a line whose time is 0 is taken as unsaid there.
    ///
    /// - Parameters:
    ///   - kind: The kind's name, compared without case.
    ///   - index: The state's index.
    ///   - time: The library's time in seconds.
    ///   - random: The library's random numbers.
    /// - Returns: The line, or `nil` when the chat has no such kind or the kind no lines.
    mutating func chooseLine(
        of kind: String, forState index: Int, time: Float, random: inout WindowsRandom
    ) -> [UInt8]? {
        guard let chatIndex = states[index]?.chat, let chat = chats[chatIndex],
            let kindIndex = chat.kindIndex(named: kind)
        else { return nil }
        let lines = chat.kinds[kindIndex].lines
        let count = lines.count { !($0.time > time) }
        if count <= 0 {
            var bestTime: Float = 0
            var best: [UInt8]?
            for line in lines where bestTime == 0 || line.time < bestTime {
                best = line.text
                bestTime = line.time
            }
            return best
        }
        var number = Int32(truncatingLikeX86: Double(random.nextFraction() * Float(count)))
        for (lineIndex, line) in lines.enumerated() where !(line.time > time) {
            number -= 1
            if number < 0 {
                chats[chatIndex]?.kinds[kindIndex].lines[lineIndex].time = time + ChatLine.recentTime
                return line.text
            }
        }
        return nil
    }

    /// Returns the reply of highest priority whose keys fit a message, and the line chosen from it
    /// (the choice in `BotReplyChat`).
    ///
    /// Every reply is tried in turn with one match, which keeps what earlier match keys set. A reply that fits and
    /// counts more than the best so far takes a random number to choose its line. As in id's code the choice counts
    /// the lines not said lately but then walks all of them, and the best priority is kept as a whole number.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - state: The bot's state, whose name and gender the keys test.
    ///   - time: The library's time in seconds.
    ///   - random: The library's random numbers.
    /// - Returns: The reply, or `nil` when none fits.
    func chooseReply(
        to message: [UInt8], state: BotChatState, time: Float, random: inout WindowsRandom
    ) -> ChosenReply? {
        var match = ChatMatch()
        let copied = message.prefix(ChatMatch.textCapacity - 1)
        match.text.replaceSubrange(0..<copied.count, with: copied)
        var bestPriority: Int32 = -1
        var best: ChosenReply?
        for (replyIndex, reply) in replyChats.enumerated() {
            guard Self.fits(reply.keys, message: message, state: state, match: &match),
                reply.priority > Float(bestPriority)
            else { continue }
            let count = reply.lines.count { !($0.time > time) }
            var number = Int32(truncatingLikeX86: Double(random.nextFraction() * Float(count)))
            for lineIndex in reply.lines.indices {
                number -= 1
                if number < 0 {
                    best = ChosenReply(reply: replyIndex, line: lineIndex, match: match)
                    bestPriority = Int32(truncatingLikeX86: Double(reply.priority))
                    break
                }
            }
        }
        return best
    }

    /// Returns `true` if a message fits a reply chat's keys; otherwise, `false` (the key loop of `BotReplyChat`).
    ///
    /// A key with `&` must hold and one with `!` must not, either ending the test at once; otherwise the reply fits
    /// when any key without a prefix holds.
    ///
    /// - Parameters:
    ///   - keys: The keys, the last in the file first.
    ///   - message: The message.
    ///   - state: The bot's state.
    ///   - match: The match that match keys fill.
    /// - Returns: Whether the message fits.
    private static func fits(
        _ keys: [ReplyChatKey], message: [UInt8], state: BotChatState, match: inout ChatMatch
    ) -> Bool {
        var isFound = false
        for key in keys {
            var holds = false
            if key.flags.contains(.name) {
                holds = ChatText.contains(message, state.name, caseSensitive: false) != -1
            } else if key.flags.contains(.botNames) {
                holds = ChatText.contains(key.text, state.name, caseSensitive: false) != -1
            } else if key.flags.contains(.female) {
                holds = state.gender == .female
            } else if key.flags.contains(.male) {
                holds = state.gender == .male
            } else if key.flags.contains(.genderless) {
                holds = state.gender == .genderless
            } else if key.flags.contains(.variables) {
                holds = match.matches(key.pieces)
            } else if key.flags.contains(.string) {
                holds = ChatText.containsWord(message, from: 0, key.text) != nil
            }
            if key.flags.contains(.and) {
                if !holds { return false }
            } else if key.flags.contains(.not) {
                if holds { return false }
            } else if holds {
                isFound = true
            }
        }
        return isFound
    }
}
