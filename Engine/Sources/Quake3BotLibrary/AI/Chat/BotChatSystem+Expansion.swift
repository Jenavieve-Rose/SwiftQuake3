// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotExpandChatMessage`, `BotConstructChatMessage`,
// `BotCheckChatMessageIntegrety`)

import Quake3Foundation

/// What a chat line is built from: the contexts and variables it is built with.
struct ChatLineInputs {
    /// The contexts whose synonyms are chosen by weight in the built line (`mcontext`).
    var matchContext: UInt32

    /// The match whose variables the line's `\u{1}v<n>\u{1}` escapes take.
    var match: ChatMatch

    /// The contexts whose synonyms are read in the variables (`vcontext`).
    var variableContext: UInt32

    /// Whether the line is a reply, whose variables have their first words read as synonyms (`reply`).
    var isReply: Bool
}

extension BotChatSystem {
    /// Builds a chat line into a state's buffer, expanding random strings until none is left or ten times
    /// (`BotConstructChatMessage`).
    ///
    /// - Parameters:
    ///   - line: The line, with its escapes.
    ///   - index: The state's index.
    ///   - inputs: The contexts and variables.
    ///   - random: The library's random numbers.
    ///   - world: Where mistakes are reported.
    mutating func construct(
        _ line: [UInt8], intoState index: Int, inputs: ChatLineInputs, random: inout WindowsRandom,
        world: some BotLibraryImport
    ) {
        guard var state = states[index] else { return }
        var source = ChatText.string(line)
        var expansions = 0
        while expansions < 10 {
            guard expand(source, into: &state, inputs: inputs, random: &random, world: world) else { break }
            source = ChatText.string(state.message)
            expansions += 1
        }
        if expansions >= 10 {
            world.print(.warning, "too many expansions in chat message\n")
            world.print(.warning, "\(ChatText.text(state.message))\n")
        }
        states[index] = state
    }

    /// Expands a line's escapes once into a state's buffer, then chooses synonyms by weight; returns `true` if a
    /// random string was put in, which may hold escapes of its own (`BotExpandChatMessage`).
    ///
    /// A mistake ends the expansion and returns `false` with the buffer as far as it was written, its zero byte
    /// not yet written, as id's did. A line that fills the buffer writes its zero byte past it, over the lowest
    /// byte of the state's message handle, which the port clears too.
    ///
    /// - Parameters:
    ///   - line: The line.
    ///   - state: The state, whose buffer takes the result.
    ///   - inputs: The contexts and variables.
    ///   - random: The library's random numbers.
    ///   - world: Where mistakes are reported.
    /// - Returns: Whether a random string was put in.
    private func expand(
        _ line: [UInt8], into state: inout BotChatState, inputs: ChatLineInputs, random: inout WindowsRandom,
        world: some BotLibraryImport
    ) -> Bool {
        let capacity = ChatLineReader.capacity
        let text = String(gameBytes: line)
        var isExpanded = false
        var cursor = 0
        var length = 0
        while ChatText.byte(line, cursor) != 0 {
            guard line[cursor] == ChatText.escape else {
                state.message[length] = line[cursor]
                length += 1
                cursor += 1
                if length >= capacity {
                    world.print(.error, "BotConstructChat: message \"\(text)\" too long\n")
                    break
                }
                continue
            }
            cursor += 1
            switch ChatText.byte(line, cursor) {
            case UInt8(ascii: "v"):
                cursor += 1
                var number: Int32 = 0
                while ChatText.byte(line, cursor) != 0 && line[cursor] != ChatText.escape {
                    number = number &* 10 &+ Int32(Int8(bitPattern: line[cursor])) &- 48
                    cursor += 1
                }
                if ChatText.byte(line, cursor) != 0 { cursor += 1 }
                if number > Int32(ChatMatchReader.variableCount) {
                    world.print(.error, "BotConstructChat: message \(text) variable \(number) out of range\n")
                    return false
                }
                guard let value = variable(Int(number), of: inputs) else { continue }
                if length + value.count >= capacity {
                    world.print(.error, "BotConstructChat: message \(text) too long\n")
                    return false
                }
                ChatText.copy(value + [0], into: &state.message, at: length)
                length += value.count
            case UInt8(ascii: "r"):
                cursor += 1
                var name: [UInt8] = []
                while ChatText.byte(line, cursor) != 0 && line[cursor] != ChatText.escape {
                    name.append(line[cursor])
                    cursor += 1
                }
                if ChatText.byte(line, cursor) != 0 { cursor += 1 }
                guard let value = randomStrings.string(named: name, random: &random) else {
                    world.print(.error, "BotConstructChat: unknown random string \(String(gameBytes: name))\n")
                    return false
                }
                if length + value.count >= capacity {
                    world.print(.error, "BotConstructChat: message \"\(text)\" too long\n")
                    return false
                }
                ChatText.copy(value + [0], into: &state.message, at: length)
                length += value.count
                isExpanded = true
            default:
                world.print(.fatal, "BotConstructChat: message \"\(text)\" invalid escape char\n")
            }
        }
        if length < capacity {
            state.message[length] = 0
        } else {
            state.messageHandle &= ~0xFF
        }
        synonyms.replaceWeighted(in: &state.message, context: inputs.matchContext, random: &random)
        // id's text could grow past its buffer here; the port keeps the buffer's 256 bytes.
        state.message = Array(state.message.prefix(capacity))
        return isExpanded
    }

    /// Returns a variable's text with its synonyms read, or `nil` when the variable has none.
    ///
    /// Variable 8 is past id's eight, and a negative one before them: id reads whatever memory is there, the port
    /// takes them as having no text (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameters:
    ///   - number: The variable's number.
    ///   - inputs: The match and contexts.
    /// - Returns: The text.
    private func variable(_ number: Int, of inputs: ChatLineInputs) -> [UInt8]? {
        guard inputs.match.variables.indices.contains(number) else { return nil }
        let entry = inputs.match.variables[number]
        guard entry.offset >= 0 else { return nil }
        let count = min(max(Int(entry.length), 0), ChatLineReader.capacity - 1)
        var value = (0..<count).map { ChatText.byte(inputs.match.text, Int(entry.offset) + $0) } + [0]
        if inputs.isReply {
            synonyms.replaceReply(in: &value, context: inputs.variableContext)
        } else {
            synonyms.replace(in: &value, context: inputs.variableContext)
        }
        return ChatText.string(value)
    }

    /// Checks a loaded line's escapes, as id's library does with `bot_developer` set
    /// (`BotCheckChatMessageIntegrety`).
    ///
    /// Each random string is looked up, which takes a random number; id writes a missing one to its log file,
    /// which the port doesn't keep. A bad escape is reported.
    ///
    /// - Parameters:
    ///   - line: The line.
    ///   - random: The library's random numbers.
    ///   - world: Where a bad escape is reported.
    func checkLine(_ line: [UInt8], random: inout WindowsRandom, world: some BotLibraryImport) {
        var cursor = 0
        while ChatText.byte(line, cursor) != 0 {
            guard line[cursor] == ChatText.escape else {
                cursor += 1
                continue
            }
            cursor += 1
            switch ChatText.byte(line, cursor) {
            case UInt8(ascii: "v"):
                cursor += 1
                while ChatText.byte(line, cursor) != 0 && line[cursor] != ChatText.escape { cursor += 1 }
                if ChatText.byte(line, cursor) != 0 { cursor += 1 }
            case UInt8(ascii: "r"):
                cursor += 1
                var name: [UInt8] = []
                while ChatText.byte(line, cursor) != 0 && line[cursor] != ChatText.escape {
                    name.append(line[cursor])
                    cursor += 1
                }
                if ChatText.byte(line, cursor) != 0 { cursor += 1 }
                _ = randomStrings.string(named: name, random: &random)
            default:
                world.print(
                    .fatal, "BotCheckChatMessageIntegrety: message \"\(String(gameBytes: line))\" invalid escape char\n"
                )
            }
        }
    }
}
