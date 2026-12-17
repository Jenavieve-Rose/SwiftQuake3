// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_char.c (`BotLoadCharacterFromFile`)

extension BotCharacter {
    /// Returns a character read from one block of a character file, or `nil` if the file has no such block or
    /// a mistake (`BotLoadCharacterFromFile`).
    ///
    /// A character file is a list of `skill <number> { <index> <value> ... }` blocks. The reader takes the block
    /// whose number is `skill`, or the first block when `skill` is negative, and skips the others by counting
    /// braces. A mistake in the file stops the reading with an error from the precompiler; a file with no block
    /// of the skill gives `nil` with no message.
    ///
    /// ```swift
    /// let (character, messages) = BotCharacter.read("bots/sarge_c.c", skill: 4, from: source)
    /// ```
    ///
    /// - Parameters:
    ///   - file: The file's name below `botfiles`, which the character keeps.
    ///   - skill: The block's number, or a negative number for the first block.
    ///   - source: The file, opened by the library's precompiler.
    /// - Returns: The character, and the precompiler's messages in the order id printed them.
    static func read(
        _ file: String, skill: Int32, from source: PrecompilerSource
    ) -> (character: BotCharacter?, messages: [ScriptMessage]) {
        var source = source
        var character = BotCharacter(file: file, skill: 0)
        let isRead = character.readBlocks(skill: skill, from: &source)
        return (isRead ? character : nil, source.takeMessages())
    }

    /// Reads the blocks of a character file until the wanted one is read or the file ends.
    ///
    /// - Parameters:
    ///   - skill: The block's number, or a negative number for the first block.
    ///   - source: The file.
    /// - Returns: `true` if the wanted block was found and read without a mistake; otherwise, `false`.
    private mutating func readBlocks(skill: Int32, from source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.text == "skill" else {
                source.error("unknown definition \(token.text)\n")
                return false
            }
            guard source.expectToken(of: .number, subtype: 0, into: &token), source.expectToken("{") else {
                return false
            }
            // id compares its unsigned token with the signed skill, so the skill is compared as unsigned.
            guard skill < 0 || token.integerValue == UInt32(bitPattern: skill) else {
                guard Self.skipBlock(of: &source) else { return false }
                continue
            }
            self.skill = Float(token.integerValue)
            return readCharacteristics(from: &source)
        }
        return false
    }

    /// Skips the rest of a block whose opening brace was read, counting the braces inside it.
    ///
    /// - Parameter source: The file.
    /// - Returns: `true` if the block's closing brace was read; otherwise, `false` when the file ended first.
    private static func skipBlock(of source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        var depth = 1
        while depth > 0 {
            guard source.expectAnyToken(into: &token) else { return false }
            if token.text == "{" {
                depth += 1
            } else if token.text == "}" {
                depth -= 1
            }
        }
        return true
    }

    /// Reads the numbered values of a block up to its closing brace, or to the end of the file, which id accepts
    /// as the end of the block.
    ///
    /// - Parameter source: The file, just after the block's opening brace.
    /// - Returns: `true` if the block was read without a mistake; otherwise, `false`.
    private mutating func readCharacteristics(from source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        while source.expectAnyToken(into: &token) {
            if token.text == "}" { break }
            guard token.kind == .number, token.numberFlags.contains(.integer) else {
                source.error("expected integer index, found \(token.text)\n")
                return false
            }
            let index = Int32(bitPattern: token.integerValue)
            guard index >= 0, index <= Self.characteristicCount else {
                source.error("characteristic index out of range [0, \(Self.characteristicCount)]\n")
                return false
            }
            guard values[Int(index)] == nil else {
                source.error("characteristic \(index) already initialized\n")
                return false
            }
            guard source.expectAnyToken(into: &token) else { return false }
            if token.kind == .number {
                values[Int(index)] =
                    token.numberFlags.contains(.float)
                    ? .float(Float(token.floatValue)) : .integer(Int32(bitPattern: token.integerValue))
            } else if token.kind == .string {
                values[Int(index)] = .text(token.text.withoutDoubleQuotes)
            } else {
                source.error("expected integer, float or string, found \(token.text)\n")
                return false
            }
        }
        return true
    }
}
