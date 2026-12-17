// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_char.c (`botcharacters`, `BotCharacterFromHandle`, `BotFindCachedCharacter`)

/// The characters the library holds, each under a handle from 1 to ``handleCount`` (`botcharacters`,
/// `be_ai_char.c`).
///
/// The game loads a character for each bot (``BotLibrary/loadCharacter(_:skill:world:)``) and reads its
/// characteristics by handle. A loaded character also serves as a cache: loading the same file at the same skill
/// again gives the same handle, unless the library's `bot_reloadcharacters` variable is set. Handle 0 means no
/// character. The table belongs to the library, not to a global.
///
/// ```swift
/// let handle = library.loadCharacter("bots/sarge_c.c", skill: 4, world: world)
/// let aggression = library.characteristicFloat(handle, 33, world: world)
/// ```
public struct BotCharacters: Sendable, Equatable {
    /// The number of handles, one for each client (`MAX_CLIENTS`).
    public static let handleCount = 64

    /// The file the library falls back on for a skill a bot's file lacks, below `botfiles` (`DEFAULT_CHARACTER`).
    public static let defaultFile = "bots/default_c.c"

    /// The characters by handle, `nil` where a handle is free; index 0 is never used.
    var slots = [BotCharacter?](repeating: nil, count: handleCount + 1)

    /// Creates a table with no characters.
    public init() {}

    /// Accesses the character under `handle`, `nil` for a handle out of range or free.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The character, or `nil` when `handle` is out of range or free.
    public subscript(handle: Int32) -> BotCharacter? {
        get { slots.indices.contains(Int(handle)) && handle > 0 ? slots[Int(handle)] : nil }
        set { if slots.indices.contains(Int(handle)) && handle > 0 { slots[Int(handle)] = newValue } }
    }

    /// The lowest free handle, or `nil` when every handle is in use.
    var freeHandle: Int32? {
        (1...Self.handleCount).first { slots[$0] == nil }.map(Int32.init)
    }

    /// Returns the character under a handle, or `nil` after printing why there is none (`BotCharacterFromHandle`).
    ///
    /// - Parameters:
    ///   - handle: The handle.
    ///   - world: Where the fatal message is printed.
    /// - Returns: The character.
    func character(_ handle: Int32, world: some BotLibraryImport) -> BotCharacter? {
        guard handle > 0, handle <= Self.handleCount else {
            world.print(.fatal, "character handle \(handle) out of range\n")
            return nil
        }
        guard let character = slots[Int(handle)] else {
            world.print(.fatal, "invalid character \(handle)\n")
            return nil
        }
        return character
    }

    /// Returns the handle of a loaded character of a file at a skill, or 0 (`BotFindCachedCharacter`).
    ///
    /// Skills match when they differ by less than 0.01, the difference taken in single precision and compared in
    /// double, as id's `fabs` does.
    ///
    /// - Parameters:
    ///   - file: The file's name, compared exactly.
    ///   - skill: The skill, or a negative number for any skill.
    /// - Returns: The lowest such handle, or 0.
    func cachedHandle(file: String, skill: Float) -> Int32 {
        for handle in 1...Self.handleCount {
            guard let character = slots[handle], character.file == file else { continue }
            if skill < 0 || abs(Double(character.skill - skill)) < 0.01 { return Int32(handle) }
        }
        return 0
    }
}
