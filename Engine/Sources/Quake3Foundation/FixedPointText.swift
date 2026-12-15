// SPDX-License-Identifier: GPL-2.0-or-later

extension Double {
    /// Returns the number written as C's `printf` writes it with `%W.Pf`: `fractionDigits` digits after the
    /// point, padded with spaces on the left to `width` characters.
    ///
    /// The engine prints timings and rates with formats such as `%5.2f` and `%3.1f`. This rounds the number's
    /// exact binary value, halves to even, as the C library does, so the text matches id's to the last digit
    /// without the variadic `String(format:)`.
    ///
    /// ```swift
    /// let text = 1.125.fixedPointText(fractionDigits: 2, width: 5)  // " 1.12"
    /// ```
    ///
    /// - Parameters:
    ///   - fractionDigits: The digits after the point, from 0 to 9; with 0 there is no point.
    ///   - width: The least number of characters; shorter text gets spaces on its left.
    /// - Returns: The text.
    public func fixedPointText(fractionDigits: Int, width: Int = 0) -> String {
        let digits = Swift.min(Swift.max(fractionDigits, 0), 9)
        var text: String
        if isNaN {
            text = "nan"
        } else if isInfinite {
            text = "inf"
        } else {
            let magnitude = Swift.abs(self)
            text = Self.decimalText(of: magnitude, fractionDigits: digits)
        }
        if sign == .minus, !isNaN { text = "-" + text }
        let padding = Swift.max(width - text.count, 0)
        return String(repeating: " ", count: padding) + text
    }

    /// Returns the digits of a finite, non-negative number rounded to `fractionDigits` places.
    ///
    /// The number is its integer significand times a power of two; scaled by a power of ten it is a fraction
    /// whose integer part and remainder give the digits and the rounding. Numbers of 2^64 and more, which the
    /// engine never prints this way, fall back to Swift's shortest text.
    ///
    /// - Parameters:
    ///   - magnitude: The number, finite and not negative.
    ///   - fractionDigits: The digits after the point, from 0 to 9.
    /// - Returns: The digits with the point.
    private static func decimalText(of magnitude: Double, fractionDigits: Int) -> String {
        let isSubnormal = magnitude.exponentBitPattern == 0
        let significand = UInt128(magnitude.significandBitPattern) | (isSubnormal ? 0 : 1 << 52)
        let exponent = isSubnormal ? -1074 : Int(magnitude.exponentBitPattern) - 1075
        guard exponent <= 11 else { return "\(magnitude)" }
        var power: UInt128 = 1
        for _ in 0..<fractionDigits { power *= 10 }
        let scaled = significand * power
        var units: UInt128
        if exponent >= 0 {
            units = scaled << exponent
        } else if -exponent >= 127 {
            units = 0
        } else {
            let shift = -exponent
            units = scaled >> shift
            let remainder = scaled & ((1 << shift) - 1)
            let half: UInt128 = 1 << (shift - 1)
            if remainder > half || (remainder == half && units & 1 == 1) { units += 1 }
        }
        var text = String(units)
        if text.count <= fractionDigits { text = String(repeating: "0", count: fractionDigits + 1 - text.count) + text }
        guard fractionDigits > 0 else { return text }
        text.insert(".", at: text.index(text.endIndex, offsetBy: -fractionDigits))
        return text
    }
}

extension BinaryInteger {
    /// Returns the number in decimal, padded on the left to `width` characters, as C's `%Wi` or `%0Wi` writes it.
    ///
    /// ```swift
    /// let name = "demo" + 7.paddedText(width: 4, with: "0")  // "demo0007"
    /// ```
    ///
    /// - Parameters:
    ///   - width: The least number of characters.
    ///   - padding: The character added on the left: a space, or `0` for a non-negative number.
    /// - Returns: The text.
    public func paddedText(width: Int, with padding: Character = " ") -> String {
        let text = String(self)
        return String(repeating: padding, count: Swift.max(width - text.count, 0)) + text
    }
}
