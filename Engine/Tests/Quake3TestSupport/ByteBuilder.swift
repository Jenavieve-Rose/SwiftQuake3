// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// A buffer that tests append little-endian values to, to make fixtures for decoders.
///
/// With it a suite can prove real decoding without retail files. Start with an empty builder, append the
/// fields in file order, then pass ``data`` to the decoder. ``count`` gives the offset of the next field.
///
/// ```swift
/// var builder = ByteBuilder()
/// builder.append(text: "IBSP", paddedTo: 4)
/// builder.append(Int32(46))
/// // builder.data holds 8 bytes: "IBSP", then 2E 00 00 00.
/// ```
public struct ByteBuilder: Sendable {
    /// The bytes written so far.
    public private(set) var data = Data()

    /// Creates an empty builder.
    public init() {}

    /// The number of bytes written so far, which is the offset of the next value.
    public var count: Int { data.count }

    /// Appends an integer in little-endian order.
    ///
    /// The type decides the size, so spell it out at the call.
    ///
    /// ```swift
    /// builder.append(UInt16(0x1234))  // 34 12
    /// ```
    ///
    /// - Parameter value: The integer to write, in as many bytes as its type is wide.
    public mutating func append<Value: FixedWidthInteger>(_ value: Value) {
        for byteIndex in 0..<(Value.bitWidth / 8) {
            data.append(UInt8(truncatingIfNeeded: value >> (8 * byteIndex)))
        }
    }

    /// Appends a 32-bit float as its IEEE 754 bit pattern in little-endian order.
    ///
    /// ```swift
    /// builder.append(Float(1))  // 00 00 80 3F
    /// ```
    ///
    /// - Parameter value: The number to write, in four bytes.
    public mutating func append(_ value: Float) {
        append(value.bitPattern)
    }

    /// Appends bytes unchanged.
    ///
    /// ```swift
    /// builder.append(bytes: [0xFF, 0xD8])
    /// ```
    ///
    /// - Parameter bytes: The bytes to write, in order.
    public mutating func append(bytes: some Sequence<UInt8>) {
        data.append(contentsOf: bytes)
    }

    /// Appends text in a fixed-width, zero-padded field, as the game's file formats store names.
    ///
    /// Text that fills the field gets no terminating zero, and longer text is cut to the field's width.
    ///
    /// ```swift
    /// builder.append(text: "IBSP", paddedTo: 6)  // 49 42 53 50 00 00
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text to write, as its UTF-8 bytes. The game's own names are ASCII.
    ///   - width: The field's size in bytes, zero or more. Zero writes nothing.
    public mutating func append(text: String, paddedTo width: Int) {
        let bytes = Array(text.utf8.prefix(width))
        data.append(contentsOf: bytes)
        data.append(contentsOf: repeatElement(0, count: width - bytes.count))
    }
}
