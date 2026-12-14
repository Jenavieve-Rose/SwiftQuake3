// SPDX-License-Identifier: GPL-2.0-or-later

/// A bounds-checked reader of little-endian values.
///
/// Every decoder of a file format reads through one. Make one for a whole file, then ``section(_:at:count:)``
/// for each part its header points to. Each read checks the bytes that are left first, and one that fails
/// throws ``MalformedDataError`` and leaves the reader where it was. Copies share the file's bytes.
///
/// ```swift
/// var reader = BinaryReader(bytes, file: "maps/q3dm1.bsp")
/// let identifier = try reader.readText(width: 4)
/// let version = try reader.read(Int32.self)
/// ```
///
/// A decoder that loads only part of a large file says where the part starts with `startingAt`, so that
/// ``offset`` and the errors still count from the start of the file.
public struct BinaryReader: Sendable {
    /// The loaded bytes, normally the whole file, shared by every section's reader.
    private let bytes: [UInt8]

    /// The part of ``bytes`` this reader may read.
    private let range: Range<Int>

    /// The distance in bytes from the start of the file to the first loaded byte.
    private let origin: Int

    /// The index in ``bytes`` of the next value.
    private var position: Int

    /// The file's name for error messages.
    public let file: String

    /// The section's name for error messages, or an empty string for the whole file.
    public let section: String

    /// The distance in bytes from the start of the file to the next value.
    public var offset: Int { origin + position }

    /// Creates a reader over a whole file, or over a part that was loaded by itself.
    ///
    /// - Parameters:
    ///   - bytes: The file's contents, or the loaded part.
    ///   - file: The file's path in the game's search path, for error messages.
    ///   - section: A name for the data within the file, for error messages. Empty means the whole file.
    ///   - origin: The distance in bytes from the start of the file to the first of `bytes`.
    public init(_ bytes: [UInt8], file: String, section: String = "", startingAt origin: Int = 0) {
        self.init(bytes, range: bytes.indices, origin: origin, file: file, section: section)
    }

    /// Creates a reader over part of a file.
    ///
    /// - Parameters:
    ///   - bytes: The loaded bytes.
    ///   - range: The readable part, inside `bytes`.
    ///   - origin: The distance in bytes from the start of the file to the first of `bytes`.
    ///   - file: The file's name.
    ///   - section: The part's name.
    private init(_ bytes: [UInt8], range: Range<Int>, origin: Int, file: String, section: String) {
        self.bytes = bytes
        self.range = range
        self.file = file
        self.section = section
        self.origin = origin
        position = range.lowerBound
    }

    /// The number of bytes left to read.
    public var remaining: Int { range.upperBound - position }

    /// A Boolean value that indicates whether everything has been read.
    public var isAtEnd: Bool { remaining == 0 }

    /// Reads an integer.
    ///
    /// ```swift
    /// let count = try reader.read(Int32.self)
    /// ```
    ///
    /// - Parameter type: The integer's type, which decides its size.
    /// - Returns: The value.
    /// - Throws: ``MalformedDataError`` when too few bytes are left.
    public mutating func read<Value: FixedWidthInteger>(_ type: Value.Type) throws(MalformedDataError) -> Value {
        let width = Value.bitWidth / 8
        try require(width)
        var value: Value = 0
        for index in 0..<width {
            value |= Value(truncatingIfNeeded: bytes[position + index]) << (8 * index)
        }
        position += width
        return value
    }

    /// Reads a 32-bit float from its IEEE 754 bit pattern.
    ///
    /// ```swift
    /// let radius = try reader.readFloat()
    /// ```
    ///
    /// - Returns: The number, which can be infinite or not a number.
    /// - Throws: ``MalformedDataError`` when too few bytes are left.
    public mutating func readFloat() throws(MalformedDataError) -> Float {
        Float(bitPattern: try read(UInt32.self))
    }

    /// Reads three floats.
    ///
    /// ```swift
    /// let origin = try reader.readVector()
    /// ```
    ///
    /// - Returns: The vector, read in x, y, z order.
    /// - Throws: ``MalformedDataError`` when fewer than 12 bytes are left.
    public mutating func readVector() throws(MalformedDataError) -> Vector3 {
        try require(12)
        return Vector3(try readFloat(), try readFloat(), try readFloat())
    }

    /// Reads bytes unchanged.
    ///
    /// ```swift
    /// let pixels = try reader.readBytes(width * height * 4)
    /// ```
    ///
    /// - Parameter count: The number of bytes.
    /// - Returns: The bytes.
    /// - Throws: ``MalformedDataError`` when `count` is negative or too few bytes are left.
    public mutating func readBytes(_ count: Int) throws(MalformedDataError) -> [UInt8] {
        try require(count)
        defer { position += count }
        return Array(bytes[position..<(position + count)])
    }

    /// Reads text from a field of fixed width.
    ///
    /// ```swift
    /// let shaderName = try reader.readText(width: 64)
    /// ```
    ///
    /// - Parameter width: The field's size in bytes, all of which are consumed.
    /// - Returns: The text before the first zero byte, or the whole field if it has none.
    /// - Throws: ``MalformedDataError`` when `width` is negative or too few bytes are left.
    public mutating func readText(width: Int) throws(MalformedDataError) -> String {
        String(gameBytes: try readBytes(width).prefix { $0 != 0 })
    }

    /// Reads text up to a zero byte, which is consumed but not returned.
    ///
    /// ```swift
    /// let name = try reader.readTerminatedText()
    /// ```
    ///
    /// - Returns: The text.
    /// - Throws: ``MalformedDataError`` when no zero byte is left.
    public mutating func readTerminatedText() throws(MalformedDataError) -> String {
        guard let end = bytes[position..<range.upperBound].firstIndex(of: 0) else {
            throw malformed("text has no terminating zero")
        }
        defer { position = end + 1 }
        return String(gameBytes: bytes[position..<end])
    }

    /// Moves past bytes without reading them.
    ///
    /// ```swift
    /// try reader.skip(8)
    /// ```
    ///
    /// - Parameter count: The number of bytes.
    /// - Throws: ``MalformedDataError`` when `count` is negative or too few bytes are left.
    public mutating func skip(_ count: Int) throws(MalformedDataError) {
        try require(count)
        position += count
    }

    /// Returns a reader limited to part of this one's data.
    ///
    /// This reader does not move.
    ///
    /// ```swift
    /// var planes = try reader.section("planes", at: lump.offset, count: lump.length)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The part's name, for error messages.
    ///   - start: The distance in bytes from the start of this reader's data to the part.
    ///   - count: The part's size in bytes.
    /// - Returns: A reader at the part's start. Its offsets are still measured from the start of the file.
    /// - Throws: ``MalformedDataError`` when the part does not lie inside this reader's data.
    public func section(
        _ name: String, at start: Int, count: Int
    ) throws(MalformedDataError) -> BinaryReader {
        guard start >= 0, count >= 0, start <= range.count, count <= range.count - start else {
            throw MalformedDataError(
                file: file, section: name, offset: origin + range.lowerBound,
                reason: "\(count) bytes at \(start) lie outside its \(range.count) bytes")
        }
        let lowerBound = range.lowerBound + start
        return BinaryReader(
            bytes, range: lowerBound..<(lowerBound + count), origin: origin, file: file, section: name)
    }

    /// Returns an error at the reader's position, for a decoder that finds a bad value.
    ///
    /// ```swift
    /// guard version == 46 else { throw reader.malformed("version \(version), not 46") }
    /// ```
    ///
    /// - Parameter reason: What is wrong, in a few words.
    /// - Returns: The error, ready to throw.
    public func malformed(_ reason: String) -> MalformedDataError {
        MalformedDataError(file: file, section: section, offset: offset, reason: reason)
    }

    /// Checks that a number of bytes can be read.
    ///
    /// - Parameter count: The number of bytes.
    /// - Throws: ``MalformedDataError`` when `count` is negative or more than ``remaining``.
    private func require(_ count: Int) throws(MalformedDataError) {
        guard count >= 0, count <= remaining else {
            throw malformed("needs \(count) bytes, \(remaining) left")
        }
    }
}
