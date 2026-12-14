// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A reader of a message from another machine (`MSG_Read…`, `msg.c`).
///
/// Anyone can send a message, so every read first checks that the message has the bits, and throws when it
/// hasn't. id reads on past the end and asks afterwards.
///
/// ```swift
/// var message = MessageReader(received.body)
/// let acknowledged: Int32 = try message.read()
/// let text = try message.readText()
/// ```
public struct MessageReader: Sendable {
    /// The layout of the numbers.
    ///
    /// A packet can change it after its header.
    public var mode: MessageMode

    /// The message and the place of the next bit.
    private var source: BitSource

    /// Creates a reader at the start of a message.
    ///
    /// - Parameters:
    ///   - bytes: The message.
    ///   - mode: The layout of the numbers.
    public init(_ bytes: [UInt8], mode: MessageMode = .bits) {
        self.mode = mode
        source = BitSource(bytes)
    }

    /// The number of bits read so far.
    public var bitPosition: Int { source.position }

    /// Reads a number without a sign (`MSG_ReadBits`).
    ///
    /// ```swift
    /// let number = try message.read(width: 10)
    /// ```
    ///
    /// - Parameter width: The number of bits, 1 to 32. In ``MessageMode/bytes`` only 8, 16 and 32 exist.
    /// - Returns: The number. With 32 bits it can be negative.
    /// - Throws: ``MalformedDataError`` when the message ends first, or doesn't have numbers of that width.
    public mutating func read(width: Int) throws(MalformedDataError) -> Int32 {
        guard 1...32 ~= width else { throw malformed("bad bits \(width)") }
        switch mode {
        case .bytes: return Int32(bitPattern: try readBytes(width: width))
        case .bits: return Int32(bitPattern: try readCodes(width: width))
        }
    }

    /// Reads a number whose highest bit is its sign (`MSG_ReadBits` with a negative width).
    ///
    /// ```swift
    /// let viewHeight = try message.readSigned(width: 8)
    /// ```
    ///
    /// - Parameter width: The number of bits, 1 to 32. In ``MessageMode/bytes`` only 8, 16 and 32 exist.
    /// - Returns: The number.
    /// - Throws: ``MalformedDataError`` when the message ends first, or doesn't have numbers of that width.
    public mutating func readSigned(width: Int) throws(MalformedDataError) -> Int32 {
        let unused = Int32(32 - width)
        return (try read(width: width) << unused) >> unused
    }

    /// Reads an integer of as many bits as its type has (`MSG_ReadByte`, `MSG_ReadShort`, `MSG_ReadLong`).
    ///
    /// ```swift
    /// let sequence: Int32 = try message.read()
    /// ```
    ///
    /// - Returns: The integer, of at most 32 bits.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    public mutating func read<Value: FixedWidthInteger>() throws(MalformedDataError) -> Value {
        Value(truncatingIfNeeded: try read(width: Value.bitWidth))
    }

    /// Reads one bit.
    ///
    /// - Returns: The bit.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    public mutating func readBit() throws(MalformedDataError) -> Bool {
        try read(width: 1) == 1
    }

    /// Reads bytes unchanged (`MSG_ReadData`).
    ///
    /// ```swift
    /// let block = try message.readBytes(Int(size))
    /// ```
    ///
    /// - Parameter count: The number of bytes. A negative one is an error.
    /// - Returns: The bytes.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    public mutating func readBytes(_ count: Int) throws(MalformedDataError) -> [UInt8] {
        guard count >= 0 else { throw malformed("\(count) bytes") }
        var bytes: [UInt8] = []
        for _ in 0..<count { bytes.append(try read()) }
        return bytes
    }

    /// Returns an error at the reader's place, for a value that makes no sense.
    ///
    /// ```swift
    /// guard index < 1024 else { throw message.malformed("configuration string \(index)") }
    /// ```
    ///
    /// - Parameter reason: What is wrong, in a few words.
    /// - Returns: The error, ready to throw.
    public func malformed(_ reason: String) -> MalformedDataError {
        MalformedDataError(file: "message", offset: source.position >> 3, reason: reason)
    }

    /// Reads a plain number, the lowest byte first.
    ///
    /// - Parameter width: 8, 16 or 32.
    /// - Returns: The number's bits.
    /// - Throws: ``MalformedDataError`` when the message ends first, the width is another, or the last read ended
    ///   inside a byte.
    private mutating func readBytes(width: Int) throws(MalformedDataError) -> UInt32 {
        guard width == 8 || width == 16 || width == 32 else { throw malformed("bad bits \(width)") }
        let start = source.position >> 3
        guard source.position & 7 == 0, source.bytes.count - start >= width / 8 else { throw malformed("too short") }
        source.position += width
        return (0..<width / 8).reduce(0) { $0 | UInt32(source.bytes[start + $1]) << UInt32($1 * 8) }
    }

    /// Reads the plain bits of a number, then the codes of its whole bytes.
    ///
    /// - Parameter width: 1 to 32.
    /// - Returns: The number's bits.
    /// - Throws: ``MalformedDataError`` when the message ends first. A writer always leaves a bit unused, so a read
    ///   that takes the very last one counts as too far, as with id.
    private mutating func readCodes(width: Int) throws(MalformedDataError) -> UInt32 {
        var value: UInt32 = 0
        let plain = width & 7
        for place in 0..<plain {
            guard let bit = source.next() else { throw malformed("too short") }
            if bit { value |= 1 << UInt32(place) }
        }
        for place in stride(from: plain, to: width, by: 8) {
            guard let byte = MessageCode.shared.read(from: &source) else { throw malformed("too short") }
            value |= byte << UInt32(place)
        }
        guard source.position >> 3 < source.bytes.count else { throw malformed("too short") }
        return value
    }
}
