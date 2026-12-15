// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The bytecode's own C library, which the retail game module was built with (`bg_lib.c`).
///
/// The module reads numbers from text with these, not the system's: `atof` reads no exponent, works in single
/// precision and adds each decimal digit as it goes, and `sscanf` reads each number where the last stopped and
/// ignores the rest of its format. A byte from 0x80 up is a negative `char`, so it counts as white space. A native
/// module that read numbers any other way would spawn some entities a little differently.
///
/// ```swift
/// QVMLibrary.integer(from: " -12x")         // -12
/// QVMLibrary.float(from: "0.1")             // 0.1 summed in single precision
/// QVMLibrary.floats(from: "1 2.5 -3", count: 3)  // [1, 2.5, -3]
/// ```
public enum QVMLibrary {
    /// Returns the whole number at the start of `text`, after white space and a sign (`atoi`).
    ///
    /// Reading stops at the first byte that isn't a digit; text with no digits gives 0.
    ///
    /// - Parameter text: The text.
    /// - Returns: The number, wrapping as 32-bit arithmetic does.
    public static func integer(from text: String) -> Int32 {
        var reader = ByteReader(text)
        return reader.integer()
    }

    /// Returns the number at the start of `text`, after white space and a sign (`atof`).
    ///
    /// The digits before a point are read only when the text doesn't start with the point.
    ///
    /// - Parameter text: The text.
    /// - Returns: The number in single precision; 0 when there is none.
    public static func float(from text: String) -> Float {
        var reader = ByteReader(text)
        return reader.float(isLeadingPointRead: true)
    }

    /// Returns `count` numbers read one after another from `text`, as `sscanf` with `%f` for each reads them.
    ///
    /// Each number starts where the last stopped (`_atof`). Past the end of the text each is 0. Unlike `atof`, a
    /// number that starts with its point reads as 0 and leaves the reader at the point.
    ///
    /// - Parameters:
    ///   - text: The text, such as an entity's `origin` value.
    ///   - count: How many numbers to read.
    /// - Returns: The numbers.
    public static func floats(from text: String, count: Int) -> [Float] {
        var reader = ByteReader(text)
        return (0..<count).map { _ in reader.float(isLeadingPointRead: false) }
    }

    /// Returns `count` whole numbers read one after another from `text`, as `sscanf` with `%i` for each reads them.
    ///
    /// Each starts where the last stopped (`_atoi`); past the end of the text each is 0.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - count: How many numbers to read.
    /// - Returns: The numbers.
    public static func integers(from text: String, count: Int) -> [Int32] {
        var reader = ByteReader(text)
        return (0..<count).map { _ in reader.integer() }
    }
}

/// A place in a text's bytes, read as the bytecode's library reads a `const char *`.
///
/// The bytes end with a zero, as a C string does, so that reading past the last byte finds it.
///
/// ```swift
/// var reader = ByteReader("12 34")
/// reader.integer()  // 12
/// reader.integer()  // 34
/// ```
struct ByteReader {
    /// The text's bytes and a closing zero.
    private let bytes: [UInt8]

    /// The index of the next byte to read.
    private var index = 0

    /// Creates a reader at the start of a text.
    ///
    /// - Parameter text: The text, one byte for each scalar.
    init(_ text: String) { bytes = text.gameBytes + [0] }

    /// The byte at the reader, read as a signed `char`; 0 at the end.
    private var current: Int8 { Int8(bitPattern: bytes[min(index, bytes.count - 1)]) }

    /// Returns the next byte as a signed `char`, and moves past it.
    ///
    /// - Returns: The byte; 0 at the end, where the reader stays.
    private mutating func next() -> Int8 {
        let byte = current
        index += 1
        return byte
    }

    /// Skips white space: every byte up to a space, and every byte from 0x80 up.
    ///
    /// - Returns: `true` if a byte other than the end follows; otherwise, `false`.
    private mutating func skipSpace() -> Bool {
        while current <= 0x20 {
            guard current != 0 else { return false }
            index += 1
        }
        return true
    }

    /// Reads a sign, when there is one.
    ///
    /// - Returns: −1 after a minus, and 1 otherwise.
    private mutating func sign() -> Int32 {
        switch UInt8(bitPattern: current) {
        case UInt8(ascii: "+"):
            index += 1
            return 1
        case UInt8(ascii: "-"):
            index += 1
            return -1
        default: return 1
        }
    }

    /// Returns the value of a digit byte, or `nil` for any other byte.
    ///
    /// - Parameter byte: The byte, as a signed `char`.
    /// - Returns: The digit's value.
    private static func digit(_ byte: Int8) -> Int32? {
        (0x30...0x39).contains(byte) ? Int32(byte) - 0x30 : nil
    }

    /// Reads a whole number (`atoi` and `_atoi`).
    ///
    /// The reader stays put when only white space is left, as `_atoi` doesn't move its pointer then; otherwise it
    /// stops one byte past the first byte that isn't a digit.
    ///
    /// - Returns: The number, wrapping as 32-bit arithmetic does.
    mutating func integer() -> Int32 {
        let start = index
        guard skipSpace() else {
            index = start
            return 0
        }
        let sign = sign()
        var value: Int32 = 0
        while let digit = Self.digit(next()) { value = value &* 10 &+ digit }
        return value &* sign
    }

    /// Reads a number in single precision (`atof` and `_atof`).
    ///
    /// `atof` reads `.5` as one half; `_atof`'s digit holds `'0'` until it reads one, so it reads `.5` as 0 and
    /// stops at the point. Either way the reader stops one byte past the first byte that isn't part of the number.
    ///
    /// - Parameter isLeadingPointRead: Whether a point at the start begins the fraction, as in `atof`.
    /// - Returns: The number; 0 when only white space is left.
    mutating func float(isLeadingPointRead: Bool) -> Float {
        guard skipSpace() else { return 0 }
        let sign: Float = sign() < 0 ? -1 : 1
        var value: Float = 0
        var byte: Int8 = 0x30
        if current != 0x2E {
            repeat {
                byte = next()
                guard let digit = Self.digit(byte) else { break }
                value = value * 10 + Float(digit)
            } while true
        } else if isLeadingPointRead {
            byte = next()
        }
        if byte == 0x2E {
            var fraction: Float = 0.1
            repeat {
                guard let digit = Self.digit(next()) else { break }
                value += Float(digit) * fraction
                fraction *= 0.1
            } while true
        }
        return value * sign
    }
}
