// SPDX-License-Identifier: GPL-2.0-or-later

/// A reader of 32-bit little-endian words, in the order a C structure lays them out.
///
/// The client's values that a module hands the renderer (`refEntity_t`, `refdef_t`, `polyVert_t`) are C structures
/// of 4-byte fields. A bridge reads one from module memory as words, and ``RenderEntity`` and the others are made
/// from those words field by field; their `words` give the same words back, so that a recording keeps every bit,
/// the bits of a float that is not a number included.
///
/// ```swift
/// var reader = MemoryWords(bytes)
/// let reType = reader.integer()
/// let origin = reader.vector()
/// ```
public struct MemoryWords: Sendable {
    /// The bytes, four to a word.
    private let bytes: [UInt8]

    /// The offset in bytes of the next word.
    private var offset = 0

    /// Creates a reader at the first word of `bytes`.
    ///
    /// - Parameter bytes: The structure's bytes. Words past the end read as zero.
    public init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// Reads the next word as it is.
    ///
    /// - Returns: The word.
    public mutating func word() -> UInt32 {
        defer { offset += 4 }
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    /// Reads the next word as a signed integer.
    ///
    /// - Returns: The integer.
    public mutating func integer() -> Int32 { Int32(bitPattern: word()) }

    /// Reads the next word as a float, keeping its bits.
    ///
    /// - Returns: The float.
    public mutating func float() -> Float { Float(bitPattern: word()) }

    /// Reads the next three words as a vector.
    ///
    /// - Returns: The vector.
    public mutating func vector() -> Vector3 { Vector3(float(), float(), float()) }

    /// Reads the next nine words as an axis: forward, left and up.
    ///
    /// - Returns: The axis.
    public mutating func axis() -> Axis { Axis(forward: vector(), left: vector(), up: vector()) }

    /// Reads the next bytes.
    ///
    /// - Parameter count: How many bytes, a multiple of 4.
    /// - Returns: The bytes, zero past the end.
    public mutating func bytes(_ count: Int) -> [UInt8] {
        defer { offset += count }
        return (offset..<(offset + count)).map { $0 < bytes.count ? bytes[$0] : 0 }
    }
}

/// A writer of 32-bit little-endian words, the inverse of ``MemoryWords``.
///
/// ```swift
/// var writer = WordWriter()
/// writer.append(orientation.origin)
/// let bytes = writer.bytes
/// ```
public struct WordWriter: Sendable {
    /// The words written so far, as bytes.
    public private(set) var bytes: [UInt8] = []

    /// Creates an empty writer.
    public init() {}

    /// Appends a word.
    ///
    /// - Parameter word: The word.
    public mutating func append(word: UInt32) {
        bytes += [UInt8(word & 0xff), UInt8(word >> 8 & 0xff), UInt8(word >> 16 & 0xff), UInt8(word >> 24)]
    }

    /// Appends a signed integer.
    ///
    /// - Parameter integer: The integer.
    public mutating func append(_ integer: Int32) { append(word: UInt32(bitPattern: integer)) }

    /// Appends a float's bits.
    ///
    /// - Parameter float: The float.
    public mutating func append(_ float: Float) { append(word: float.bitPattern) }

    /// Appends a vector's three floats.
    ///
    /// - Parameter vector: The vector.
    public mutating func append(_ vector: Vector3) {
        append(vector.x)
        append(vector.y)
        append(vector.z)
    }

    /// Appends an axis's nine floats: forward, left and up.
    ///
    /// - Parameter axis: The axis.
    public mutating func append(_ axis: Axis) {
        append(axis.forward)
        append(axis.left)
        append(axis.up)
    }

    /// Appends bytes as they are.
    ///
    /// - Parameter raw: The bytes, a multiple of 4.
    public mutating func append(raw: [UInt8]) { bytes += raw }

    /// The words written so far, as eight hexadecimal digits each with a tab in front, as the recording writes
    /// them.
    public var hexadecimalFields: String {
        var text = ""
        text.reserveCapacity(bytes.count / 4 * 9)
        var reader = MemoryWords(bytes)
        for _ in 0..<(bytes.count / 4) { text += "\t" + reader.word().hexadecimalWord }
        return text
    }
}

extension UInt32 {
    /// The number as eight lower-case hexadecimal digits, as C's `%08x` writes it.
    ///
    /// ```swift
    /// UInt32(0x3f80_0000).hexadecimalWord  // "3f800000"
    /// ```
    public var hexadecimalWord: String {
        let digits: [UInt8] = Array("0123456789abcdef".utf8)
        var text = [UInt8](repeating: 0, count: 8)
        for index in 0..<8 { text[index] = digits[Int(self >> (28 - 4 * UInt32(index)) & 15)] }
        return String(decoding: text, as: UTF8.self)
    }
}
