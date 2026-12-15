// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A value given to ``QVMFormat/format(_:_:)``, as the bytecode passes each argument in one 32-bit word.
///
/// ```swift
/// QVMFormat.format("%s scored %i", .string("Sarge"), .integer(20))
/// ```
public enum QVMArgument: Sendable {
    /// A whole number, for `%i`, `%d`, `%c` and the specifiers the library doesn't know.
    case integer(Int32)

    /// A number in single precision, for `%f`.
    case float(Float)

    /// Text, for `%s`; `nil` prints `(null)`.
    case string(String?)
}

/// The bytecode's own `vsprintf`, which every text the retail game module makes goes through (`bg_lib.c`).
///
/// It knows `%c`, `%d`, `%i`, `%f`, `%s` and `%%`, with a width, a precision, `-` and `0`. Any other specifier
/// prints its argument's low byte as a character. `%f` writes the whole part, then takes each decimal digit by
/// cutting and multiplying in single precision, so it never rounds; `%s` pads on the right whatever its flags say.
/// A native module that used Swift's formatting would print some numbers differently.
///
/// ```swift
/// QVMFormat.format("%5.2f|%-4i|%3s", .float(1.239), .integer(7), .string("a"))  // "    1.23|7   |a  "
/// ```
public enum QVMFormat {
    /// The flags a specifier can have.
    private struct Flags: OptionSet {
        /// The bits.
        let rawValue: Int

        /// Pad on the right (`LADJUST`).
        static let leftAdjust = Flags(rawValue: 4)

        /// Pad with zeros (`ZEROPAD`).
        static let zeroPad = Flags(rawValue: 0x80)
    }

    /// Returns `format` with each specifier replaced by the next argument (`vsprintf`).
    ///
    /// An argument of the wrong kind for its specifier is read as the bytecode would read its word: a float's bits
    /// as a whole number, and a whole number as a float's bits. Text where a number is wanted reads as 0, and a
    /// missing argument as 0.
    ///
    /// - Parameters:
    ///   - format: The format, one byte for each scalar.
    ///   - arguments: The values, in order.
    /// - Returns: The text.
    public static func format(_ format: String, _ arguments: QVMArgument...) -> String {
        Self.format(format, arguments: arguments)
    }

    /// Returns `format` with each specifier replaced by the next of `arguments` (`vsprintf`).
    ///
    /// - Parameters:
    ///   - format: The format, one byte for each scalar.
    ///   - arguments: The values, in order.
    /// - Returns: The text, up to the first zero byte.
    public static func format(_ format: String, arguments: [QVMArgument]) -> String {
        let text = format.gameBytes + [0]
        var output: [UInt8] = []
        var position = 0
        var next = 0
        func argument() -> QVMArgument {
            defer { next += 1 }
            return arguments.indices.contains(next) ? arguments[next] : .integer(0)
        }
        while true {
            while text[position] != 0, text[position] != UInt8(ascii: "%") {
                output.append(text[position])
                position += 1
            }
            guard text[position] != 0 else { break }
            position += 1
            let specifier = Specifier(reading: text, at: &position)
            switch specifier.conversion {
            case UInt8(ascii: "d"), UInt8(ascii: "i"):
                addInteger(argument().word, width: specifier.width, flags: specifier.flags, to: &output)
            case UInt8(ascii: "f"):
                addFloat(argument().float, width: specifier.width, precision: specifier.precision, to: &output)
            case UInt8(ascii: "s"):
                addString(argument().text, width: specifier.width, precision: specifier.precision, to: &output)
            case UInt8(ascii: "%"): output.append(specifier.conversion)
            default: output.append(UInt8(truncatingIfNeeded: argument().word))
            }
        }
        // The text is a C string, so a zero that `%c` wrote ends it.
        return String(gameBytes: output.prefix { $0 != 0 })
    }

    /// One conversion of a format: its flags, its width and precision, and the byte that ends it.
    ///
    /// `vsprintf` reads these one byte at a time after a `%`; the port reads them all, then converts.
    ///
    /// ```swift
    /// var position = 1
    /// let specifier = Specifier(reading: Array("%-5.2f".utf8) + [0], at: &position)  // width 5, precision 2
    /// ```
    private struct Specifier {
        /// The flags: `-` and a leading `0`.
        var flags: Flags = []

        /// The least number of bytes to write, or 0 for no least.
        var width = 0

        /// The precision after a `.`, or -1 when there is none.
        var precision = -1

        /// The byte that names the conversion, such as `d` or `s`; 0 when the format ends first.
        var conversion: UInt8 = 0

        /// Creates the conversion that starts at `position`, just after its `%`, and moves `position` past it.
        ///
        /// A `%` at the very end runs past the format in C; the port leaves `position` on the format's last byte,
        /// its zero, so that the format ends there.
        ///
        /// - Parameters:
        ///   - text: The format, ending in a zero byte.
        ///   - position: The place to read from; afterwards, the place after the conversion.
        init(reading text: [UInt8], at position: inout Int) {
            func read() -> UInt8 {
                defer { position += 1 }
                return text[min(position, text.count - 1)]
            }
            var byte = read()
            while true {
                switch byte {
                case UInt8(ascii: "-"):
                    flags.insert(.leftAdjust)
                    byte = read()
                case UInt8(ascii: "."):
                    var number = 0
                    byte = read()
                    while QVMFormat.isDigit(byte) {
                        number = 10 &* number &+ Int(byte) - 0x30
                        byte = read()
                    }
                    precision = number < 0 ? -1 : number
                case UInt8(ascii: "0"):
                    flags.insert(.zeroPad)
                    byte = read()
                case UInt8(ascii: "1")...UInt8(ascii: "9"):
                    var number = 0
                    repeat {
                        number = 10 &* number &+ Int(byte) - 0x30
                        byte = read()
                    } while QVMFormat.isDigit(byte)
                    width = number
                default:
                    conversion = byte
                    if byte == 0 { position = text.count - 1 }
                    return
                }
            }
        }
    }

    /// Returns `true` if `byte` is a decimal digit; otherwise, `false`.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it is one of `0` to `9`.
    fileprivate static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }

    /// Writes a whole number (`AddInt`).
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - width: The least number of bytes to write.
    ///   - flags: Whether to pad on the right, and with zeros.
    ///   - output: The text so far.
    private static func addInteger(_ value: Int32, width: Int, flags: Flags, to output: inout [UInt8]) {
        var digits: [UInt8] = []
        var rest = value < 0 ? 0 &- value : value
        repeat {
            digits.append(UInt8(truncatingIfNeeded: 0x30 &+ rest % 10))
            rest /= 10
        } while rest != 0
        if value < 0 { digits.append(UInt8(ascii: "-")) }
        let pad = flags.contains(.zeroPad) ? UInt8(ascii: "0") : UInt8(ascii: " ")
        let padding = max(width - digits.count, 0)
        if !flags.contains(.leftAdjust) { output += [UInt8](repeating: pad, count: padding) }
        output += digits.reversed()
        if flags.contains(.leftAdjust) { output += [UInt8](repeating: pad, count: padding) }
    }

    /// Writes a number with a fraction (`AddFloat`).
    ///
    /// The width pads only the whole part. Each decimal digit is the whole part of ten times the fraction left, in
    /// single precision, so the last digit is cut rather than rounded.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - width: The least number of bytes for the whole part and its sign.
    ///   - precision: The number of decimal digits; −1 means six.
    ///   - output: The text so far.
    private static func addFloat(_ value: Float, width: Int, precision: Int, to output: inout [UInt8]) {
        var fraction = value < 0 ? -value : value
        var digits: [UInt8] = []
        var whole = Int32(truncating: fraction)
        repeat {
            digits.append(UInt8(truncatingIfNeeded: 0x30 &+ whole % 10))
            whole /= 10
        } while whole != 0
        if value < 0 { digits.append(UInt8(ascii: "-")) }
        output += [UInt8](repeating: UInt8(ascii: " "), count: max(width - digits.count, 0))
        output += digits.reversed()
        let count = precision < 0 ? 6 : precision
        guard count > 0 else { return }
        output.append(UInt8(ascii: "."))
        for _ in 0..<count {
            fraction -= Float(Int32(truncating: fraction))
            fraction *= 10
            output.append(UInt8(truncatingIfNeeded: 0x30 &+ Int32(truncating: fraction) % 10))
        }
    }

    /// Writes text (`AddString`).
    ///
    /// - Parameters:
    ///   - text: The text, or `nil` for `(null)`, which ignores the precision.
    ///   - width: The least number of bytes to write; the rest are spaces on the right.
    ///   - precision: The most bytes of the text to write, or −1 for all.
    ///   - output: The text so far.
    private static func addString(_ text: String?, width: Int, precision: Int, to output: inout [UInt8]) {
        var bytes = (text ?? "(null)").gameBytes
        if let end = bytes.firstIndex(of: 0) { bytes = Array(bytes[..<end]) }
        if text != nil, precision >= 0 { bytes = Array(bytes.prefix(precision)) }
        output += bytes
        output += [UInt8](repeating: UInt8(ascii: " "), count: max(width - bytes.count, 0))
    }
}

extension QVMArgument {
    /// The argument's 32-bit word, as `%i` reads it: a float's bits, or 0 for text.
    fileprivate var word: Int32 {
        switch self {
        case .integer(let value): value
        case .float(let value): Int32(bitPattern: value.bitPattern)
        case .string: 0
        }
    }

    /// The argument as `%f` reads it: a whole number's bits as a float, or 0 for text.
    fileprivate var float: Float {
        switch self {
        case .integer(let value): Float(bitPattern: UInt32(bitPattern: value))
        case .float(let value): value
        case .string: 0
        }
    }

    /// The argument as `%s` reads it: `nil` for a number.
    fileprivate var text: String? {
        if case .string(let text) = self { return text }
        return nil
    }
}
