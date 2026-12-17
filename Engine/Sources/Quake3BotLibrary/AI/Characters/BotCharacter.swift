// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_char.c (`bot_character_t`, `bot_characteristic_t`, `MAX_CHARACTERISTICS`)

/// One value of a bot's character: a number or a text (`bot_characteristic_t`, `be_ai_char.c`).
///
/// A character file gives each value as a whole number, a number with a fraction or quoted text, and the kind it
/// was written as decides how the game may read it: a whole number reads as a float too, a fraction reads as a
/// whole number by truncation, and text reads only as text.
///
/// ```swift
/// if case .text(let name) = character[0] { print(name) }
/// ```
public enum Characteristic: Sendable, Equatable {
    /// A whole number (`CT_INTEGER`).
    case integer(Int32)

    /// A number with a fraction (`CT_FLOAT`).
    case float(Float)

    /// Text, game text with one scalar per byte (`CT_STRING`).
    case text(String)
}

/// A bot's character at one skill: its file, its skill and its numbered characteristics (`bot_character_t`,
/// `be_ai_char.c`).
///
/// The library reads characters from the files below `botfiles/bots` (`BotLoadCharacterFromFile`), each holding a
/// block of characteristics for some skills, and makes characters for skills between two blocks by interpolation
/// (`BotInterpolateCharacters`). The game reads a characteristic by its number, from 0 to
/// ``characteristicCount`` − 1, through the library's handles (``BotCharacters``).
///
/// ```swift
/// var character = BotCharacter(file: "bots/sarge_c.c", skill: 4)
/// character[2] = .float(0.5)
/// ```
public struct BotCharacter: Sendable, Equatable {
    /// The number of characteristics the game may read (`MAX_CHARACTERISTICS`).
    public static let characteristicCount = 80

    /// The file the character was read from, below `botfiles`, as the game named it.
    public var file: String

    /// The character's skill: the number of the file's block it was read from, or the skill it was interpolated
    /// for.
    public var skill: Float

    /// The characteristics by number, `nil` where the file gives none.
    ///
    /// There is one more than ``characteristicCount``: id's file reader accepts the number 80 and stores it past
    /// the end of the 80 the game may read, in the one extra entry its allocation has. Nothing reads that entry
    /// back but the reader's check for a number given twice.
    var values = [Characteristic?](repeating: nil, count: characteristicCount + 1)

    /// Creates a character with no characteristics.
    ///
    /// - Parameters:
    ///   - file: The file it comes from.
    ///   - skill: Its skill.
    public init(file: String, skill: Float) {
        self.file = file
        self.skill = skill
    }

    /// Accesses the characteristic numbered `index`, from 0 to ``characteristicCount`` (the last one being the
    /// extra entry described in ``values``).
    ///
    /// - Parameter index: The characteristic's number.
    /// - Returns: The characteristic, or `nil` when none is set at `index`.
    public subscript(index: Int) -> Characteristic? {
        get { values[index] }
        set { values[index] = newValue }
    }

    /// Fills each characteristic this character lacks with the default character's (`BotDefaultCharacteristics`).
    ///
    /// - Parameter defaults: The default character, read from `bots/default_c.c` at the same skill.
    mutating func fillMissing(from defaults: BotCharacter) {
        for index in 0..<Self.characteristicCount where values[index] == nil {
            values[index] = defaults.values[index]
        }
    }

    /// Returns a character between two others, each float that both have scaled between them and every other
    /// value the first one's (`BotInterpolateCharacters`).
    ///
    /// The scale is `(skill − first.skill) / (second.skill − first.skill)`, in single precision. A value the first
    /// character has as a float but the second hasn't is left out, as id's loop leaves it.
    ///
    /// ```swift
    /// let character = BotCharacter.interpolating(skillOne, skillFour, skill: 2.5)
    /// ```
    ///
    /// - Parameters:
    ///   - first: The character of the lower skill, whose file the result names.
    ///   - second: The character of the higher skill.
    ///   - skill: The skill wanted.
    /// - Returns: The character.
    static func interpolating(_ first: BotCharacter, _ second: BotCharacter, skill: Float) -> BotCharacter {
        var result = BotCharacter(file: first.file, skill: skill)
        let scale = (skill - first.skill) / (second.skill - first.skill)
        for index in 0..<characteristicCount {
            switch (first.values[index], second.values[index]) {
            case (.float(let low), .float(let high)): result.values[index] = .float(low + (high - low) * scale)
            case (.integer(let value), _): result.values[index] = .integer(value)
            case (.text(let text), _): result.values[index] = .text(text)
            default: break
            }
        }
        return result
    }
}
