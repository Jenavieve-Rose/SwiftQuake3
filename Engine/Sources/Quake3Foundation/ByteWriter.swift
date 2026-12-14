// SPDX-License-Identifier: GPL-2.0-or-later

/// A buffer that little-endian values are appended to, the counterpart of ``BinaryReader``.
///
/// Write the fields in file order, then take ``bytes``.
///
/// ```swift
/// var writer = ByteWriter()
/// writer.write(Int32(46))  // 2E 00 00 00
/// ```
public struct ByteWriter: Sendable {
    /// The bytes written so far.
    public private(set) var bytes: [UInt8] = []

    /// Creates an empty writer.
    public init() {}

    /// Appends an integer, in as many bytes as its type is wide.
    ///
    /// ```swift
    /// writer.write(UInt16(0x1234))  // 34 12
    /// ```
    ///
    /// - Parameter value: The integer to write.
    public mutating func write<Value: FixedWidthInteger>(_ value: Value) {
        for index in 0..<(Value.bitWidth / 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> (8 * index)))
        }
    }

    /// Appends a 32-bit float as its IEEE 754 bit pattern.
    ///
    /// ```swift
    /// writer.write(Float(1))  // 00 00 80 3F
    /// ```
    ///
    /// - Parameter value: The number to write.
    public mutating func write(_ value: Float) {
        write(value.bitPattern)
    }

    /// Appends bytes unchanged.
    ///
    /// ```swift
    /// writer.write(bytes: [0xFF, 0xD8])
    /// ```
    ///
    /// - Parameter newBytes: The bytes to write, in order.
    public mutating func write(bytes newBytes: some Sequence<UInt8>) {
        bytes.append(contentsOf: newBytes)
    }

    /// Appends text in a fixed-width field, padded with zeros.
    ///
    /// Text that fills the field gets no terminating zero, and longer text is cut.
    ///
    /// ```swift
    /// writer.write(text: "IBSP", width: 6)  // 49 42 53 50 00 00
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text to write.
    ///   - width: The field's size in bytes, zero or more.
    public mutating func write(text: String, width: Int) {
        let field = text.gameBytes.prefix(width)
        bytes.append(contentsOf: field)
        bytes.append(contentsOf: repeatElement(0, count: width - field.count))
    }
}
