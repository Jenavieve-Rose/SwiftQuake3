// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.c (`PS_ReadNumber`, `NumberValue`)

import Quake3Foundation

extension ScriptLexer {
    /// Reads a number in any of its forms, then its `l` and `u` marks, and works out its values (`PS_ReadNumber`).
    ///
    /// id's quirks stay: a hexadecimal number takes `a` to `f` but of the capitals only `A`; a decimal number may
    /// have several points, and one that starts with `0` is octal unless an `8` or `9` follows.
    ///
    /// - Parameter token: The token, whose kind becomes ``ScriptTokenKind/number``.
    /// - Returns: `true` if it was read; `false` for one too long.
    mutating func readNumber(into token: inout ScriptToken) -> Bool {
        token.kind = .number
        var text: [UInt8] = []
        var flags = NumberFlags()
        defer { token.text = String(gameBytes: text) }
        let marker = byte(at: position + 1)
        if current == UInt8(ascii: "0") && (marker == UInt8(ascii: "x") || marker == UInt8(ascii: "X")) {
            text += [current, marker]
            position += 2
            while Self.isHexadecimalDigit(current) {
                text.append(current)
                position += 1
                if text.count >= ScriptToken.maximumLength {
                    error("hexadecimal number longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                    return false
                }
            }
            flags.insert(.hexadecimal)
        } else if current == UInt8(ascii: "0") && (marker == UInt8(ascii: "b") || marker == UInt8(ascii: "B")) {
            text += [current, marker]
            position += 2
            while current == UInt8(ascii: "0") || current == UInt8(ascii: "1") {
                text.append(current)
                position += 1
                if text.count >= ScriptToken.maximumLength {
                    error("binary number longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                    return false
                }
            }
            flags.insert(.binary)
        } else {
            var isOctal = current == UInt8(ascii: "0")
            var hasPoint = false
            while true {
                if current == UInt8(ascii: ".") {
                    hasPoint = true
                } else if current == UInt8(ascii: "8") || current == UInt8(ascii: "9") {
                    isOctal = false
                } else if !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(current) {
                    break
                }
                text.append(current)
                position += 1
                if text.count >= ScriptToken.maximumLength - 1 {
                    error("number longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                    return false
                }
            }
            flags.insert(isOctal ? .octal : .decimal)
            if hasPoint { flags.insert(.float) }
        }
        for _ in 0..<2 {
            if (current == UInt8(ascii: "l") || current == UInt8(ascii: "L")) && !flags.contains(.long) {
                position += 1
                flags.insert(.long)
            } else if (current == UInt8(ascii: "u") || current == UInt8(ascii: "U"))
                && flags.isDisjoint(with: [.unsigned, .float])
            {
                position += 1
                flags.insert(.unsigned)
            }
        }
        (token.integerValue, token.floatValue) = Self.numberValue(of: text, flags: flags)
        if !flags.contains(.float) { flags.insert(.integer) }
        token.subtype = flags.rawValue
        return true
    }

    /// Returns `true` if id's reader takes a byte as a hexadecimal digit: `0` to `9`, `a` to `f`, or `A`;
    /// otherwise, `false`.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it continues a hexadecimal number.
    private static func isHexadecimalDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
            || byte == UInt8(ascii: "A")
    }

    /// Returns the values of a number's text (`NumberValue`).
    ///
    /// The arithmetic is id's: the whole value is 32 bits and wraps, as `unsigned long` did on id's Windows build;
    /// the fraction's divisor is 32 bits too, so it wraps after ten places. A float stops at a second point, with
    /// no whole value. A float that ends at its point adds the zero after its text as a digit, as id's reader did
    /// with the cleared token's next byte.
    ///
    /// ```swift
    /// ScriptLexer.numberValue(of: Array("0x1f".utf8), flags: .hexadecimal)  // (31, 31.0)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The number's text, without its `l` and `u` marks.
    ///   - flags: Its base, and whether it is a float.
    /// - Returns: The whole value and the floating-point value.
    static func numberValue(of text: [UInt8], flags: NumberFlags) -> (integer: UInt32, float: Double) {
        let digits = text.map { UInt32(truncatingIfNeeded: Int32($0) - 48) }
        var integer: UInt32 = 0
        if flags.contains(.float) {
            var float: Double = 0
            var divisor: UInt32 = 0
            var index = 0
            while index < text.count {
                if text[index] == UInt8(ascii: ".") {
                    if divisor != 0 { return (0, float) }
                    divisor = 10
                    index += 1
                }
                let digit = Double(index < text.count ? Int32(text[index]) - 48 : -48)
                if divisor != 0 {
                    float += digit / Double(divisor)
                    divisor &*= 10
                } else {
                    float = float * 10 + digit
                }
                index += 1
            }
            return (WindowsConversion.unsignedLong(float), float)
        } else if flags.contains(.decimal) {
            for digit in digits { integer = integer &* 10 &+ digit }
        } else if flags.contains(.hexadecimal) {
            for byte in text.dropFirst(2) {
                let value: UInt32 =
                    (97...102).contains(byte)
                    ? UInt32(byte) - 87
                    : (65...70).contains(byte)
                        ? UInt32(byte) - 55
                        : UInt32(truncatingIfNeeded: Int32(byte) - 48)
                integer = (integer &<< 4) &+ value
            }
        } else if flags.contains(.octal) {
            for digit in digits.dropFirst() { integer = (integer &<< 3) &+ digit }
        } else if flags.contains(.binary) {
            for digit in digits.dropFirst(2) { integer = (integer &<< 1) &+ digit }
        }
        return (integer, Double(integer))
    }
}
