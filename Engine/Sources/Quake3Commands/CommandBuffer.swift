// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The text of commands waiting to run (`cmd_text`, `cmd.c`).
///
/// Key bindings, scripts and the server add text here, and the host takes it out a line at a time once a
/// frame. Lines end at a line break, or at a semicolon outside quotes. The `wait` command sets
/// ``waitFrames``, which leaves the rest of the text for a later frame.
///
/// ```swift
/// var buffer = CommandBuffer()
/// try buffer.append("bind x quit; echo done\n")
/// while let line = buffer.nextLine() { run(line) }
/// ```
///
/// Most code adds text through ``CommandContext/addCommandText(_:)``, which reports an overflow on the console.
public struct CommandBuffer: Sendable {
    /// The most text the buffer holds, in bytes (`MAX_CMD_BUFFER`, `cmd.c`).
    public static let capacity = 16_384

    /// The size of id's line buffer in bytes, with its terminating zero (`MAX_CMD_LINE`, `cmd.c`).
    public static let lineSize = 1024

    /// The number of frames to let pass before the next line (`cmd_wait`).
    ///
    /// Each frame with text left counts it down. A negative number never reaches zero, as in id's code, so it
    /// blocks the buffer for good.
    public var waitFrames: Int32 = 0

    /// The text, after `start` bytes that have been taken.
    private var bytes: [UInt8] = []

    /// The position in `bytes` of the first byte not yet taken.
    private var start = 0

    /// Creates an empty buffer.
    public init() {}

    /// The number of bytes waiting.
    public var count: Int { bytes.count - start }

    /// Adds text after everything else (`Cbuf_AddText`).
    ///
    /// No line break is added, so two calls can make one line.
    ///
    /// ```swift
    /// try buffer.append("vid_restart\n")
    /// ```
    ///
    /// - Parameter text: The text, used up to its first zero byte.
    /// - Throws: ``CommandBufferOverflow/append`` when the buffer would be full. Nothing is added then.
    public mutating func append(_ text: String) throws(CommandBufferOverflow) {
        let added = text.gameBytes.prefix { $0 != 0 }
        guard count + added.count < Self.capacity else { throw .append }
        compact()
        bytes += added
    }

    /// Adds text and a line break before everything else (`Cbuf_InsertText`).
    ///
    /// Scripts use this, so their lines run before whatever followed the `exec`.
    ///
    /// ```swift
    /// try buffer.insert("echo first")
    /// ```
    ///
    /// - Parameter text: The text, used up to its first zero byte.
    /// - Throws: ``CommandBufferOverflow/insert`` when it doesn't fit. Nothing is added then.
    public mutating func insert(_ text: String) throws(CommandBufferOverflow) {
        let added = text.gameBytes.prefix { $0 != 0 } + [UInt8(ascii: "\n")]
        guard count + added.count <= Self.capacity else { throw .insert }
        bytes.replaceSubrange(0..<start, with: added)
        start = 0
    }

    /// Takes the next line, unless the buffer is waiting (`Cbuf_Execute`).
    ///
    /// A line longer than 1,023 bytes is split there, and id's code loses the byte at the split.
    ///
    /// ```swift
    /// while let line = buffer.nextLine() { run(line) }
    /// ```
    ///
    /// - Returns: The line without its separator, or `nil` when the frame has nothing more to run.
    public mutating func nextLine() -> String? {
        guard count > 0 else { return nil }
        if waitFrames != 0 {
            waitFrames &-= 1
            return nil
        }
        let length = min(lineLength(), Self.lineSize - 1)
        let line = String(gameBytes: bytes[start..<(start + length)])
        start = min(start + length + 1, bytes.count)
        if count == 0 { compact() }
        return line
    }

    /// Returns the length of the first line, without its separator.
    ///
    /// - Returns: The length in bytes.
    private func lineLength() -> Int {
        var isQuoted = false
        for (offset, byte) in bytes[start...].enumerated() {
            switch byte {
            case UInt8(ascii: "\""): isQuoted.toggle()
            case UInt8(ascii: ";") where !isQuoted: return offset
            case UInt8(ascii: "\n"), UInt8(ascii: "\r"): return offset
            default: break
            }
        }
        return count
    }

    /// Drops the bytes already taken.
    private mutating func compact() {
        bytes.removeFirst(start)
        start = 0
    }
}

/// The reason text could not be added to a ``CommandBuffer``.
///
/// The text is lost and the engine goes on, as in id's code, which only prints ``message``.
///
/// ```swift
/// do { try buffer.append(text) } catch { print(error.message) }
/// ```
public enum CommandBufferOverflow: Error, Equatable, Sendable {
    /// Text to go last didn't fit.
    case append

    /// Text to go first didn't fit.
    case insert

    /// The line id's code prints, with its line break.
    public var message: String {
        switch self {
        case .append: "Cbuf_AddText: overflow\n"
        case .insert: "Cbuf_InsertText overflowed\n"
        }
    }
}
