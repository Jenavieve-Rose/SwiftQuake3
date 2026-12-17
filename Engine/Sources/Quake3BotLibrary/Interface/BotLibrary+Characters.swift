// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_char.c (`BotLoadCharacter`, `BotLoadCharacterSkill`, `BotLoadCachedCharacter`,
// `BotInterpolateCharacters`, `BotFreeCharacter`, `BotShutdownCharacters`)

import Quake3Foundation

extension BotLibrary {
    /// Loads a bot's character at a skill and returns its handle, or 0 when no character could be loaded
    /// (`BotLoadCharacter`).
    ///
    /// The skill is kept between 1 and 5. Skills 1, 4 and 5 are read from the file; any other skill is made by
    /// interpolating between the file's skills 1 and 4, or 4 and 5. Each skill read takes the characteristics it
    /// lacks from the default character (`bots/default_c.c`), and a file without the skill falls back on the
    /// default character's, then on the file's first skill. Loaded characters are reused while the library's
    /// `bot_reloadcharacters` variable is 0.
    ///
    /// ```swift
    /// let handle = library.loadCharacter("bots/sarge_c.c", skill: 2.5, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - file: The character file below `botfiles`.
    ///   - skill: The skill, from 1 to 5.
    ///   - world: Where messages are printed.
    /// - Returns: The character's handle, from 1 to ``BotCharacters/handleCount``, or 0.
    public mutating func loadCharacter(_ file: String, skill: Float, world: some BotLibraryImport) -> Int32 {
        var skill = skill
        if skill < 1 {
            skill = 1
        } else if skill > 5 {
            skill = 5
        }
        if skill == 1 || skill == 4 || skill == 5 { return loadCharacterSkill(file, skill: skill, world: world) }
        let cached = characters.cachedHandle(file: file, skill: skill)
        if cached != 0 {
            world.print(.message, "loaded cached skill \(Self.text(of: skill)) from \(file)\n")
            return cached
        }
        let (low, high): (Float, Float) = skill < 4 ? (1, 4) : (4, 5)
        let first = loadCharacterSkill(file, skill: low, world: world)
        guard first != 0 else { return 0 }
        let second = loadCharacterSkill(file, skill: high, world: world)
        guard second != 0 else { return first }
        // id then writes the character to its log file (`BotDumpCharacter`), which the port doesn't keep.
        return interpolateCharacters(first, second, skill: skill, world: world)
    }

    /// Loads a character at a skill, its missing characteristics filled from the default character
    /// (`BotLoadCharacterSkill`).
    ///
    /// - Parameters:
    ///   - file: The character file.
    ///   - skill: The skill.
    ///   - world: Where messages are printed.
    /// - Returns: The handle, or 0.
    mutating func loadCharacterSkill(_ file: String, skill: Float, world: some BotLibraryImport) -> Int32 {
        let defaults = loadCachedCharacter(BotCharacters.defaultFile, skill: skill, reload: false, world: world)
        let reload = Int32(truncatingLikeX86: Double(variables.value(of: "bot_reloadcharacters"))) != 0
        let handle = loadCachedCharacter(file, skill: skill, reload: reload, world: world)
        if defaults != 0, handle != 0, let defaultCharacter = characters[defaults] {
            characters[handle]?.fillMissing(from: defaultCharacter)
        }
        return handle
    }

    /// Loads a character at a skill, trying the file's skill, the default character's, then the first skill of
    /// each, and reusing a loaded one at each step unless reloading (`BotLoadCachedCharacter`).
    ///
    /// - Parameters:
    ///   - file: The character file.
    ///   - skill: The skill, rounded to the nearest whole number for reading.
    ///   - reload: Whether loaded characters are read again rather than reused.
    ///   - world: Where messages are printed.
    /// - Returns: The handle, or 0 when every handle is in use or nothing could be loaded.
    mutating func loadCachedCharacter(
        _ file: String, skill: Float, reload: Bool, world: some BotLibraryImport
    ) -> Int32 {
        guard let handle = characters.freeHandle else { return 0 }
        let defaultFile = BotCharacters.defaultFile
        if !reload, let cached = cached(file, skill: skill) {
            world.print(.message, "loaded cached skill \(Self.text(of: skill)) from \(file)\n")
            return cached
        }
        let wholeSkill = Int32(truncatingLikeX86: Double(skill) + 0.5)
        if let character = readCharacter(file, skill: wholeSkill, world: world) {
            characters[handle] = character
            world.print(.message, "loaded skill \(wholeSkill) from \(file)\n")
            return handle
        }
        world.print(.warning, "couldn't find skill \(wholeSkill) in \(file)\n")
        if !reload, let cached = cached(defaultFile, skill: skill) {
            world.print(.message, "loaded cached default skill \(wholeSkill) from \(file)\n")
            return cached
        }
        if let character = readCharacter(defaultFile, skill: wholeSkill, world: world) {
            characters[handle] = character
            world.print(.message, "loaded default skill \(wholeSkill) from \(file)\n")
            return handle
        }
        for (name, kind) in [(file, ""), (defaultFile, "default ")] {
            if !reload, let cached = cached(name, skill: -1), let character = characters[cached] {
                world.print(.message, "loaded cached \(kind)skill \(Self.text(of: character.skill)) from \(file)\n")
                return cached
            }
            if let character = readCharacter(name, skill: -1, world: world) {
                characters[handle] = character
                world.print(.message, "loaded \(kind)skill \(Self.text(of: character.skill)) from \(file)\n")
                return handle
            }
        }
        world.print(.warning, "couldn't load any skill from \(file)\n")
        return 0
    }

    /// Returns the handle of a loaded character of a file at a skill, or `nil`.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - skill: The skill, or a negative number for any.
    /// - Returns: The handle.
    private func cached(_ file: String, skill: Float) -> Int32? {
        let handle = characters.cachedHandle(file: file, skill: skill)
        return handle == 0 ? nil : handle
    }

    /// Reads a character from a file below `botfiles`, printing what the precompiler reports.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - skill: The block's number, or a negative number for the first.
    ///   - world: Where messages are printed.
    /// - Returns: The character, or `nil`.
    private mutating func readCharacter(_ file: String, skill: Int32, world: some BotLibraryImport) -> BotCharacter? {
        precompiler.environment.baseFolder = "botfiles"
        guard let source = precompiler.loadSource(file) else {
            world.print(.error, "counldn't load \(file)\n")
            return nil
        }
        let (character, messages) = BotCharacter.read(file, skill: skill, from: source)
        for message in messages { world.print(message.kind, message.text) }
        return character
    }

    /// Makes a character between two loaded ones and returns its handle, or 0 (`BotInterpolateCharacters`).
    ///
    /// - Parameters:
    ///   - first: The lower skill's handle.
    ///   - second: The higher skill's handle.
    ///   - skill: The skill wanted.
    ///   - world: Where messages are printed.
    /// - Returns: The new character's handle, or 0 when a handle is bad or every handle is in use.
    mutating func interpolateCharacters(
        _ first: Int32, _ second: Int32, skill: Float, world: some BotLibraryImport
    ) -> Int32 {
        guard let low = characters.character(first, world: world),
            let high = characters.character(second, world: world),
            let handle = characters.freeHandle
        else { return 0 }
        characters[handle] = BotCharacter.interpolating(low, high, skill: skill)
        return handle
    }

    /// Frees a character, but only while the library's `bot_reloadcharacters` variable is set: otherwise
    /// characters stay loaded for the next bot (`BotFreeCharacter`).
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - world: Where a bad handle is reported.
    public mutating func freeCharacter(_ handle: Int32, world: some BotLibraryImport) {
        guard variables.value(of: "bot_reloadcharacters") != 0 else { return }
        guard characters.character(handle, world: world) != nil else { return }
        characters[handle] = nil
    }

    /// Frees every character (`BotShutdownCharacters`).
    public mutating func shutDownCharacters() { characters = BotCharacters() }

    /// Returns a float as C's `%f` writes it: six digits after the point.
    ///
    /// ```swift
    /// BotLibrary.text(of: 2.5)  // "2.500000"
    /// ```
    ///
    /// - Parameter value: The float, which `printf` takes as a double.
    /// - Returns: The text.
    static func text(of value: Float) -> String { Double(value).fixedPointText(fractionDigits: 6) }
}
