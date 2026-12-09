// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

/// Builds little-endian byte fixtures in tests, so suites prove real decoding without retail files.
public struct ByteBuilder: Sendable {
    public private(set) var data = Data()

    public init() {}

    /// The offset at which the next value will be written.
    public var count: Int { data.count }

    public mutating func append<Value: FixedWidthInteger>(_ value: Value) {
        for byteIndex in 0..<(Value.bitWidth / 8) {
            data.append(UInt8(truncatingIfNeeded: value >> (8 * byteIndex)))
        }
    }

    public mutating func append(_ value: Float) {
        append(value.bitPattern)
    }

    public mutating func append(bytes: some Sequence<UInt8>) {
        data.append(contentsOf: bytes)
    }

    /// Writes `text` as ASCII into a fixed-width, zero-padded field, as the game's file formats do.
    /// Text longer than the field is truncated to it.
    public mutating func append(text: String, paddedTo width: Int) {
        let bytes = Array(text.utf8.prefix(width))
        data.append(contentsOf: bytes)
        data.append(contentsOf: repeatElement(0, count: width - bytes.count))
    }
}
