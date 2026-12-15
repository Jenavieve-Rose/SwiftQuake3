// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation

/// The calls a headless client made of its renderer and its sound system, one line of text a call, in order.
///
/// ``RecordingRenderer`` and ``RecordingSoundSystem`` share one, so that their calls stay in the order they were
/// made. A line is the call's name, then its arguments, each after a tab: numbers in decimal, floats and the words of
/// structures as eight hexadecimal digits of their bits. Sound calls start with `sound`. The comparison harness's
/// recording renderer (`Reference/id/client_renderer.c`) writes the same lines for id's client.
///
/// ```swift
/// let recording = CallRecording()
/// let renderer = RecordingRenderer(files: files, recording: recording)
/// renderer.clearScene()
/// recording.takeLines()  // ["clearscene"]
/// ```
public final class CallRecording {
    /// The calls since they were last taken.
    private var lines: [String] = []

    /// Creates an empty recording.
    public init() {}

    /// Adds a call.
    ///
    /// - Parameter line: The call as a line of text, without its end.
    public func record(_ line: String) { lines.append(line) }

    /// Returns the calls since the last time, and forgets them.
    ///
    /// - Returns: The calls in the order they were made.
    public func takeLines() -> [String] {
        defer { lines = [] }
        return lines
    }
}

extension Float {
    /// The float's bits as eight hexadecimal digits with a tab in front, as the recordings write a float.
    var recordedField: String { "\t" + bitPattern.hexadecimalWord }
}

extension [UInt8] {
    /// The bytes' CRC-32 as eight hexadecimal digits, as the recordings write a block of pixels or samples.
    var recordedChecksum: String {
        var checksum = CRC32()
        checksum.update(with: self)
        return checksum.value.hexadecimalWord
    }
}

extension SIMD3<Float> {
    /// The vector's three floats as recorded fields.
    var recordedFields: String { x.recordedField + y.recordedField + z.recordedField }
}
