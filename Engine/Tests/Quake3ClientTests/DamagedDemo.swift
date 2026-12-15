// SPDX-License-Identifier: GPL-2.0-or-later

/// The damaged copies of the start of `four.dm_68` that `retail-damaged-demos.txt` plays, made by the rules of
/// `damaged` in `Reference/client.py`, which changes with this file.
///
/// ```swift
/// for (name, bytes) in DamagedDemo.copies(of: original) { files.save(bytes, to: "demos/\(name)") }
/// ```
enum DamagedDemo {
    /// The retail recording's path in `pak8.pk3`.
    static let originalPath = "demos/four.dm_68"

    /// How many messages of the recording the copies keep (`KEPT_MESSAGES`).
    static let keptMessages = 150

    /// Returns the messages of a recording, as sequence numbers and bodies, without the end mark.
    ///
    /// - Parameter recording: The demo file's bytes.
    /// - Returns: The messages in order.
    static func messages(of recording: [UInt8]) -> [(sequence: Int32, body: [UInt8])] {
        var found: [(Int32, [UInt8])] = []
        var offset = 0
        while offset + 8 <= recording.count {
            let sequence = word(recording, at: offset)
            let length = word(recording, at: offset + 4)
            if length == -1 { break }
            let end = min(offset + 8 + Int(length), recording.count)
            found.append((sequence, Array(recording[(offset + 8)..<end])))
            offset += 8 + Int(length)
        }
        return found
    }

    /// Returns a recording made of messages, with the end mark unless `hasEnd` is `false`.
    ///
    /// - Parameters:
    ///   - messages: The messages.
    ///   - hasEnd: Whether the length of -1 that ends a demo follows them.
    /// - Returns: The file's bytes.
    static func recording(_ messages: [(sequence: Int32, body: [UInt8])], hasEnd: Bool = true) -> [UInt8] {
        var bytes = messages.flatMap { bytesOf($0.sequence) + bytesOf(Int32($0.body.count)) + $0.body }
        if hasEnd { bytes += bytesOf(-1) + bytesOf(-1) }
        return bytes
    }

    /// Returns the damaged copies by file name under `demos/`, in the order the capture plays them.
    ///
    /// - `start`: the first messages, whole.
    /// - `lostone`: message 40 is missing, so the next delta is from a frame never parsed.
    /// - `lostmany`: messages 60 to 99 are missing, so the next delta is from a frame too old.
    /// - `truncated`: stops in the middle of message 100.
    /// - `oversized`: message 100 claims to be longer than a message can be.
    /// - `garbage`: message 100's bytes are a pattern, byte i being (i × 37 + 11) & 255.
    ///
    /// - Parameter original: The retail recording's bytes.
    /// - Returns: The copies' names and bytes.
    static func copies(of original: [UInt8]) -> [(name: String, bytes: [UInt8])] {
        let kept = Array(messages(of: original).prefix(keptMessages))
        let (sequence, body) = kept[100]
        let garbage = (0..<body.count).map { UInt8(truncatingIfNeeded: $0 * 37 + 11) }
        let cut = recording(Array(kept[..<100]), hasEnd: false)
        return [
            ("start.dm_68", recording(kept)),
            ("lostone.dm_68", recording(Array(kept[..<40] + kept[41...]))),
            ("lostmany.dm_68", recording(Array(kept[..<60] + kept[100...]))),
            ("truncated.dm_68", cut + bytesOf(sequence) + bytesOf(Int32(body.count)) + body.prefix(body.count / 2)),
            ("oversized.dm_68", cut + bytesOf(sequence) + bytesOf(16385) + body),
            ("garbage.dm_68", recording(Array(kept[..<100]) + [(sequence, garbage)] + Array(kept[101...]))),
        ]
    }

    /// Returns the little-endian 32-bit number at a place in some bytes.
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - offset: The number's first byte.
    /// - Returns: The number.
    private static func word(_ bytes: [UInt8], at offset: Int) -> Int32 {
        Int32(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << ($1 * 8) })
    }

    /// Returns a number's four little-endian bytes.
    ///
    /// - Parameter value: The number.
    /// - Returns: Its bytes, lowest first.
    private static func bytesOf(_ value: Int32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
}
