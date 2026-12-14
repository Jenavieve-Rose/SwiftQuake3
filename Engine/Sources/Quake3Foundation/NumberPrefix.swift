// SPDX-License-Identifier: GPL-2.0-or-later

/// Numbers read from the front of text, as the C library's `atof` and `atoi` read them.
///
/// Console variables and scripts turn text into numbers this way: leading whitespace is skipped, whatever
/// follows the number is ignored, and text that starts with no number is zero. Only decimal numbers count.
/// Hexadecimal, `inf` and `nan`, which newer C libraries accept, read as id's shipped builds read them: as 0.
extension String {
    /// The floating-point number at the front of the text, or 0 when there is none.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the number and the whitespace before it.
    public var floatPrefix: Float { Float(doublePrefix) }

    /// The number of ``floatPrefix`` before it is rounded to 32 bits, for code that calculates with it first.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the number and the whitespace before it.
    public var doublePrefix: Double {
        var scanner = PrefixScanner(bytes: gameBytes)
        scanner.takeSign()
        var digitCount = scanner.takeDigits()
        if scanner.take(UInt8(ascii: ".")) { digitCount += scanner.takeDigits() }
        guard digitCount > 0 else { return 0 }
        scanner.takeExponent()
        return Double(scanner.text) ?? 0
    }

    /// The integer at the front of the text clamped to 32 bits, or 0 when there is none.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the number and the whitespace before it.
    public var integerPrefix: Int32 {
        var scanner = PrefixScanner(bytes: gameBytes)
        scanner.takeSign()
        guard scanner.takeDigits() > 0 else { return 0 }
        let isNegative = scanner.text.hasPrefix("-")
        return Int32(scanner.text) ?? (isNegative ? .min : .max)
    }
}

/// A reader that collects the bytes of one number.
///
/// ``String/floatPrefix`` and ``String/integerPrefix`` take the parts they accept, in order, and convert
/// ``text`` when the number ends.
private struct PrefixScanner {
    /// The text being read.
    private let bytes: [UInt8]

    /// The position of the next byte to read.
    private var index: Int

    /// The number's text so far.
    private(set) var text = ""

    /// Creates a scanner placed after the leading whitespace.
    ///
    /// - Parameter bytes: The text to read.
    init(bytes: [UInt8]) {
        self.bytes = bytes
        index = bytes.firstIndex { $0 != 32 && !(9...13).contains($0) } ?? bytes.count
    }

    /// Takes the next byte if it is `expected`.
    ///
    /// - Parameter expected: The byte to take.
    /// - Returns: `true` if the byte was there; otherwise, `false`.
    mutating func take(_ expected: UInt8) -> Bool {
        guard index < bytes.count, bytes[index] == expected else { return false }
        text.unicodeScalars.append(Unicode.Scalar(expected))
        index += 1
        return true
    }

    /// Takes a plus or minus sign if there is one.
    mutating func takeSign() {
        if !take(UInt8(ascii: "-")) { _ = take(UInt8(ascii: "+")) }
    }

    /// Takes decimal digits for as long as there are any.
    ///
    /// - Returns: The number of digits taken.
    mutating func takeDigits() -> Int {
        let start = index
        while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) {
            _ = take(bytes[index])
        }
        return index - start
    }

    /// Takes an exponent, unless it has no digits, when it is not part of the number.
    mutating func takeExponent() {
        let start = self
        guard take(UInt8(ascii: "e")) || take(UInt8(ascii: "E")) else { return }
        takeSign()
        if takeDigits() == 0 { self = start }
    }
}
