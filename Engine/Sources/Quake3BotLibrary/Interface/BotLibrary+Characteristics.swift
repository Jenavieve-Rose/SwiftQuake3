// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_char.c (`CheckCharacteristicIndex`, `Characteristic_Float`, `Characteristic_BFloat`,
// `Characteristic_Integer`, `Characteristic_BInteger`, `Characteristic_String`)

import Quake3Foundation

extension BotLibrary {
    /// Returns a characteristic of a character as a float, or 0 after printing why it can't
    /// (`Characteristic_Float`).
    ///
    /// A whole number is converted; text can't be.
    ///
    /// ```swift
    /// let reaction = library.characteristicFloat(handle, 6, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number, from 0 to 79.
    ///   - world: Where errors are printed.
    /// - Returns: The value, or 0.
    public func characteristicFloat(_ handle: Int32, _ index: Int32, world: some BotLibraryImport) -> Float {
        guard let value = characteristic(handle, index, world: world) else { return 0 }
        switch value {
        case .integer(let number): return Float(number)
        case .float(let number): return number
        case .text:
            world.print(.error, "characteristic \(index) is not a float\n")
            return 0
        }
    }

    /// Returns a characteristic of a character as a float kept between two bounds, or 0 after printing why it
    /// can't (`Characteristic_BFloat`).
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number.
    ///   - minimum: The lowest value given.
    ///   - maximum: The highest value given; lower than `minimum` is an error.
    ///   - world: Where errors are printed.
    /// - Returns: The bounded value, or 0.
    public func boundedCharacteristicFloat(
        _ handle: Int32, _ index: Int32, minimum: Float, maximum: Float, world: some BotLibraryImport
    ) -> Float {
        guard characters.character(handle, world: world) != nil else { return 0 }
        guard !(minimum > maximum) else {
            world.print(
                .error,
                "cannot bound characteristic \(index) between \(Self.text(of: minimum)) and "
                    + "\(Self.text(of: maximum))\n")
            return 0
        }
        let value = characteristicFloat(handle, index, world: world)
        if value < minimum { return minimum }
        if value > maximum { return maximum }
        return value
    }

    /// Returns a characteristic of a character as a whole number, or 0 after printing why it can't
    /// (`Characteristic_Integer`).
    ///
    /// A float is truncated toward zero; text can't be converted.
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number, from 0 to 79.
    ///   - world: Where errors are printed.
    /// - Returns: The value, or 0.
    public func characteristicInteger(_ handle: Int32, _ index: Int32, world: some BotLibraryImport) -> Int32 {
        guard let value = characteristic(handle, index, world: world) else { return 0 }
        switch value {
        case .integer(let number): return number
        case .float(let number): return Int32(truncatingLikeX86: Double(number))
        case .text:
            world.print(.error, "characteristic \(index) is not a integer\n")
            return 0
        }
    }

    /// Returns a characteristic of a character as a whole number kept between two bounds, or 0 after printing why
    /// it can't (`Characteristic_BInteger`).
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number.
    ///   - minimum: The lowest value given.
    ///   - maximum: The highest value given; lower than `minimum` is an error.
    ///   - world: Where errors are printed.
    /// - Returns: The bounded value, or 0.
    public func boundedCharacteristicInteger(
        _ handle: Int32, _ index: Int32, minimum: Int32, maximum: Int32, world: some BotLibraryImport
    ) -> Int32 {
        guard characters.character(handle, world: world) != nil else { return 0 }
        guard minimum <= maximum else {
            world.print(.error, "cannot bound characteristic \(index) between \(minimum) and \(maximum)\n")
            return 0
        }
        return min(max(characteristicInteger(handle, index, world: world), minimum), maximum)
    }

    /// Returns a characteristic of a character as text, or `nil` after printing why it can't
    /// (`Characteristic_String`).
    ///
    /// id copies the text into the game's buffer only when it is text; otherwise the buffer is left as it was,
    /// which `nil` stands for.
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number, from 0 to 79.
    ///   - world: Where errors are printed.
    /// - Returns: The text, or `nil`.
    public func characteristicText(_ handle: Int32, _ index: Int32, world: some BotLibraryImport) -> String? {
        guard let value = characteristic(handle, index, world: world) else { return nil }
        guard case .text(let text) = value else {
            world.print(.error, "characteristic \(index) is not a string\n")
            return nil
        }
        return text
    }

    /// Returns a characteristic of a character, or `nil` after printing why there is none
    /// (`CheckCharacteristicIndex`).
    ///
    /// - Parameters:
    ///   - handle: The character's handle.
    ///   - index: The characteristic's number.
    ///   - world: Where errors are printed.
    /// - Returns: The value.
    private func characteristic(_ handle: Int32, _ index: Int32, world: some BotLibraryImport) -> Characteristic? {
        // id finds the character twice, once in the caller and once in the check, printing for a bad handle once.
        guard let character = characters.character(handle, world: world) else { return nil }
        guard index >= 0, index < BotCharacter.characteristicCount else {
            world.print(.error, "characteristic \(index) does not exist\n")
            return nil
        }
        guard let value = character[Int(index)] else {
            world.print(.error, "characteristic \(index) is not initialized\n")
            return nil
        }
        return value
    }
}
