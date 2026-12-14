// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A message to another machine, written number by number (`MSG_Write…`, `msg.c`).
///
/// Writing never stops: the writer keeps the first thing that went wrong, ignores what follows and throws from
/// ``finished()``. The states have their own methods, such as ``write(_:from:key:)``.
///
/// ```swift
/// var message = MessageWriter()
/// message.write(Int32(serverID))
/// message.write("say hello")
/// let bytes = try message.finished()
/// ```
public struct MessageWriter: Sendable {
    /// The largest message in bytes (`MAX_MSGLEN`, `qcommon.h`).
    public static let maximumSize = 16384

    /// The layout of the numbers.
    public let mode: MessageMode

    /// The most bytes the message can have.
    public let capacity: Int

    /// What has been written.
    private var buffer = BitBuffer()

    /// The first thing that went wrong, or `nil`.
    public private(set) var failure: MessageError?

    /// Creates an empty message.
    ///
    /// - Parameters:
    ///   - mode: The layout of the numbers.
    ///   - capacity: The most bytes the message can have.
    public init(mode: MessageMode = .bits, capacity: Int = MessageWriter.maximumSize) {
        self.mode = mode
        self.capacity = capacity
    }

    /// The size of the message in bytes.
    ///
    /// A message of bits always has room for one more bit, so it counts a byte that can still be empty.
    public var count: Int {
        switch mode {
        case .bytes: buffer.bytes.count
        case .bits: buffer.bitCount == 0 ? 0 : buffer.bitCount >> 3 + 1
        }
    }

    /// Returns the message's bytes.
    ///
    /// ```swift
    /// let packet = channel.transmit(try message.finished())
    /// ```
    ///
    /// - Returns: The bytes, ready to send.
    /// - Throws: The ``failure``, if there was one.
    public func finished() throws(MessageError) -> [UInt8] {
        if let failure { throw failure }
        return writtenBytes
    }

    /// What has been written, whether or not something went wrong.
    var writtenBytes: [UInt8] { buffer.bytes + repeatElement(0, count: count - buffer.bytes.count) }

    /// Writes the lowest bits of a number (`MSG_WriteBits`).
    ///
    /// ```swift
    /// message.write(entityNumber, width: 10)
    /// ```
    ///
    /// - Parameters:
    ///   - value: The number. Bits above `width` are lost.
    ///   - width: The number of bits, 1 to 32. In ``MessageMode/bytes`` only 8, 16 and 32 exist.
    public mutating func write(_ value: Int32, width: Int) {
        // id's own check, which isn't exact: a message never fills its last bytes.
        guard capacity - count >= 4 else { return fail(.overflow(capacity: capacity)) }
        guard 1...32 ~= width else { return fail(.unsupportedWidth(width)) }
        let bits = UInt32(bitPattern: value)
        switch mode {
        case .bytes:
            guard width == 8 || width == 16 || width == 32 else { return fail(.unsupportedWidth(width)) }
            buffer.append(wholeBytes: (0..<width / 8).map { UInt8(truncatingIfNeeded: bits >> UInt32($0 * 8)) })
        case .bits:
            let plain = width & 7
            buffer.append(bits, count: plain)
            for place in stride(from: plain, to: width, by: 8) {
                MessageCode.shared.append(UInt8(truncatingIfNeeded: bits >> UInt32(place)), to: &buffer)
            }
            // Rare bytes have codes of more than eight bits. id's code writes past its buffer here.
            if count > capacity { fail(.overflow(capacity: capacity)) }
        }
    }

    /// Writes an integer in as many bits as its type has (`MSG_WriteByte`, `MSG_WriteShort`, `MSG_WriteLong`).
    ///
    /// ```swift
    /// message.write(UInt16(portIdentifier))
    /// ```
    ///
    /// - Parameter value: The integer, of at most 32 bits.
    public mutating func write<Value: FixedWidthInteger>(_ value: Value) {
        write(Int32(truncatingIfNeeded: value), width: Value.bitWidth)
    }

    /// Writes one bit.
    ///
    /// - Parameter value: The bit.
    public mutating func write(_ value: Bool) {
        write(value ? 1 : 0, width: 1)
    }

    /// Writes bytes unchanged (`MSG_WriteData`).
    ///
    /// ```swift
    /// message.write(bytes: fileBlock)
    /// ```
    ///
    /// - Parameter bytes: The bytes.
    public mutating func write(bytes: some Sequence<UInt8>) {
        for byte in bytes { write(byte) }
    }

    /// Writes text and its terminating zero (`MSG_WriteString`, `MSG_WriteBigString`).
    ///
    /// The text ends at a zero byte if it holds one. Bytes above 127 become dots, because old clients can't show
    /// them.
    ///
    /// ```swift
    /// message.write("print \"hello\"")
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - limit: How long the text can be.
    /// - Returns: `true` if the text was written; `false` if it was too long, when an empty one takes its place.
    @discardableResult
    public mutating func write(_ text: String, limit: MessageTextLimit = .standard) -> Bool {
        let bytes = text.gameBytes.prefix { $0 != 0 }
        let fits = bytes.count < limit.rawValue
        if fits { write(bytes: bytes.map { $0 > 127 ? UInt8(ascii: ".") : $0 }) }
        write(UInt8(0))
        return fits
    }

    /// Keeps the first thing that goes wrong.
    ///
    /// - Parameter error: What went wrong.
    mutating func fail(_ error: MessageError) {
        if failure == nil { failure = error }
    }
}
