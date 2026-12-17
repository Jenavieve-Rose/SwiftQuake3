// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_struct.c (`ReadStructure`, `ReadNumber`, `ReadChar`, `ReadString`)

import Quake3Foundation

extension PrecompilerSource {
    /// Reads a `{ name value … }` block and stores each field's value (`ReadStructure`).
    ///
    /// A field of several values takes them in braces, separated by commas; a `}` may end the list early. As in
    /// id's code, a list with all its values and a comma after the last leaves its `}` to end the block.
    ///
    /// ```swift
    /// var weapon = WeaponRecord()
    /// guard source.readStructure(weaponDefinition, into: &weapon) else { return nil }
    /// ```
    ///
    /// - Parameters:
    ///   - definition: The fields the block may set.
    ///   - root: The value the fields are stored in.
    /// - Returns: `true` if the block was read; otherwise, `false`, with an error, and the fields read so far
    ///   stored.
    public mutating func readStructure<Root>(_ definition: StructureDefinition<Root>, into root: inout Root) -> Bool {
        guard expectToken("{") else { return false }
        var token = ScriptToken()
        while true {
            guard expectAnyToken(into: &token) else { return false }
            if token.text == "}" { break }
            guard let field = definition.field(named: token.text) else {
                error("unknown structure field \(token.text)")
                return false
            }
            var remaining = 1
            if let length = field.arrayLength {
                remaining = length
                guard expectToken("{") else { return false }
            }
            var index = 0
            while remaining > 0 {
                remaining -= 1
                if field.arrayLength != nil && checkToken("}") { break }
                guard readField(field, into: &root, at: index) else { return false }
                index += 1
                if field.arrayLength != nil {
                    guard expectAnyToken(into: &token) else { return false }
                    if token.text == "}" { break }
                    guard token.text == "," else {
                        error("expected a comma, found \(token.text)")
                        return false
                    }
                }
            }
        }
        return true
    }

    /// Reads one value of a field and stores it.
    ///
    /// - Parameters:
    ///   - field: The field.
    ///   - root: The value the field is stored in.
    ///   - index: The value's index in the field's list, 0 for a field of one value.
    /// - Returns: `true` if the value was read; otherwise, `false`.
    private mutating func readField<Root>(_ field: StructureField<Root>, into root: inout Root, at index: Int) -> Bool {
        switch field.kind {
        case .character:
            var token = ScriptToken()
            guard expectAnyToken(into: &token) else { return false }
            if token.kind == .literal {
                field.store(&root, index, .integer(Int32(token.text.withoutSingleQuotes.gameBytes.first ?? 0)))
                return true
            }
            unreadLastToken()
            fallthrough
        case .integer, .float:
            guard let value = readNumber(for: field) else { return false }
            field.store(&root, index, value)
        case .string:
            var token = ScriptToken()
            guard expectToken(of: .string, subtype: 0, into: &token) else { return false }
            field.store(&root, index, .string(String(gameBytes: token.text.withoutDoubleQuotes.gameBytes.prefix(79))))
        case .structure:
            guard let read = field.readStructure else {
                error("BUG: no sub structure defined")
                return false
            }
            read(&self, &root, index)
        }
        return true
    }

    /// Reads a number for a field, with a minus sign before it if the field allows one, and checks its limits
    /// (`ReadNumber`).
    ///
    /// - Parameter field: The field: a character, whole number or float.
    /// - Returns: The value, or `nil` after an error.
    private mutating func readNumber<Root>(for field: StructureField<Root>) -> StructureField<Root>.Value? {
        var token = ScriptToken()
        guard expectAnyToken(into: &token) else { return nil }
        var isNegative = false
        if token.kind == .punctuation {
            guard !field.isUnsigned else {
                error("expected unsigned value, found \(token.text)")
                return nil
            }
            guard token.text == "-" else {
                error("unexpected punctuation \(token.text)")
                return nil
            }
            isNegative = true
            guard expectAnyToken(into: &token) else { return nil }
        }
        guard token.kind == .number else {
            error("expected number, found \(token.text)")
            return nil
        }
        let printed = { (value: Float) in Double(value).fixedPointText(fractionDigits: 6) }
        if token.numberFlags.contains(.float) {
            guard field.kind == .float else {
                error("unexpected float")
                return nil
            }
            let value = isNegative ? -token.floatValue : token.floatValue
            if let bounds = field.bounds, value < Double(bounds.minimum) || value > Double(bounds.maximum) {
                error("float out of range [\(printed(bounds.minimum)), \(printed(bounds.maximum))]")
                return nil
            }
            return .float(Float(value))
        }
        let integer = isNegative ? 0 &- Int32(bitPattern: token.integerValue) : Int32(bitPattern: token.integerValue)
        guard field.kind != .float else {
            if let bounds = field.bounds, Float(integer) < bounds.minimum || Float(integer) > bounds.maximum {
                error("value \(integer) out of range [\(printed(bounds.minimum)), \(printed(bounds.maximum))]")
                return nil
            }
            return .float(Float(integer))
        }
        var (minimum, maximum): (Int32, Int32) =
            field.kind == .character
            ? (field.isUnsigned ? (0, 255) : (-128, 127))
            : (field.isUnsigned ? (0, 65535) : (-32768, 32767))
        if let bounds = field.bounds {
            // id's Maximum and Minimum macros compare as floats and give a float, which the store truncates.
            minimum = Self.truncated(Float(minimum) > bounds.minimum ? Float(minimum) : bounds.minimum)
            maximum = Self.truncated(Float(maximum) < bounds.maximum ? Float(maximum) : bounds.maximum)
        }
        guard integer >= minimum && integer <= maximum else {
            error("value \(integer) out of range [\(minimum), \(maximum)]")
            return nil
        }
        return .integer(integer)
    }

    /// Returns a float truncated towards zero to a 32-bit whole number, or 0 where it doesn't fit.
    ///
    /// - Parameter value: The float.
    /// - Returns: The whole number.
    private static func truncated(_ value: Float) -> Int32 {
        guard value > -2_147_483_904 && value < 2_147_483_648 else { return 0 }
        return Int32(value.rounded(.towardZero))
    }
}
