// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` (`S_RawSamples`, `s_rawend`).
import Quake3Commands

/// Which stream raw samples belong to: the music, or the samples the client makes, such as a cinematic's.
///
/// id wrote both into one buffer; the output plays each on its own push stream, so the music keeps its own volume.
public enum RawStream: Sendable {
    /// The background track (`S_UpdateBackgroundTrack`).
    case music

    /// Samples from the client (`S_RawSamples`), such as a cinematic's sound.
    case cinematic
}

/// A run of stereo samples at the mixer's rate, with the mixer time of its first sample.
public struct RawChunk: Equatable, Sendable {
    /// The stream the samples belong to.
    public var stream: RawStream

    /// The mixer time of the first sample, in samples at 22,050 Hz (`s_rawend` before the samples).
    public var start: Int32

    /// Each sample's left value: the 16-bit sample times id's volume of 256 for full, so full scale is ±2²³.
    public var left: [Int32] = []

    /// Each sample's right value, on the same scale as ``left``.
    public var right: [Int32] = []

    /// The number of samples.
    public var count: Int32 { Int32(left.count) }

    /// The mixer time just after the last sample.
    public var end: Int32 { start &+ count }

    /// The value of full scale: a 16-bit sample of 32,768 at id's volume of 256.
    public static let fullScale: Float = 32_768 * 256
}

/// id's buffer of streamed samples: music and cinematic sound, resampled to the mixer's rate as they are added.
///
/// id kept a ring of 16,384 stereo samples and `s_rawend`, the mixer time just after the last sample written; the
/// mixer copied the ring into its paint buffer. Here the samples go out as ``RawChunk``s, each stamped with the
/// mixer time it starts at, for the output to queue in order. The rules for `s_rawend` are id's: it never falls
/// behind the card's sound time, and stopping the music sets it to 0.
///
/// ```swift
/// var raw = RawSampleBuffer()
/// raw.add(count: 441, rate: 22_050, width: 2, channels: 2, data: bytes, volume: 1, stream: .cinematic,
///         soundTime: director.clock.soundTime)
/// let chunks = raw.takeChunks()
/// ```
public struct RawSampleBuffer: Sendable {
    /// The size of id's ring of streamed samples (`MAX_RAW_SAMPLES`).
    public static let ringSamples: Int32 = 16_384

    /// The mixer's rate (`dma.speed` on the Mac).
    public static let mixerRate: Int32 = 22_050

    /// The mixer time just after the last sample added (`s_rawend`).
    public internal(set) var end: Int32 = 0

    /// The chunks added since ``takeChunks()``.
    var chunks: [RawChunk] = []

    /// What id would have printed for developers.
    var notices: [ConsoleNotice] = []

    /// Creates an empty buffer.
    public init() {}

    /// Adds samples, resampled to the mixer's rate by id's nearest-sample stepping (`S_RawSamples`).
    ///
    /// Formats other than 8- and 16-bit mono and stereo add nothing, as in id. A sample that is cut short (`data`
    /// shorter than `count` samples) ends the chunk early.
    ///
    /// - Parameters:
    ///   - count: The number of samples in `data`, at `rate`.
    ///   - rate: The samples' rate in hertz.
    ///   - width: The bytes in one sample of one channel: 1 (unsigned 8-bit) or 2 (signed 16-bit, little-endian).
    ///   - channels: 1 for mono, 2 for interleaved stereo.
    ///   - data: The samples.
    ///   - volume: The volume they are scaled by, 1 for as they are.
    ///   - stream: The stream they belong to.
    ///   - soundTime: The card's sound time (`s_soundtime`), which the samples never start before.
    public mutating func add(
        count: Int32, rate: Int32, width: Int32, channels: Int32, data: [UInt8], volume: Float, stream: RawStream,
        soundTime: Int32
    ) {
        var intVolume = Int32(256 * volume)
        if end < soundTime {
            notices.append(
                ConsoleNotice("S_RawSamples: resetting minimum: \(end) < \(soundTime)\n", isForDevelopers: true))
            end = soundTime
        }
        let scale = Float(rate) / Float(Self.mixerRate)
        if width == 1 { intVolume &*= 256 }
        var chunk = RawChunk(stream: stream, start: end)
        var index: Int32 = 0
        while (1...2).contains(width), (1...2).contains(channels) {
            let source = scale == 1 ? index : Int32(Float(index) * scale)
            guard source < count, let pair = Self.sample(source, width: width, channels: channels, in: data) else {
                break
            }
            chunk.left.append(pair.left &* intVolume)
            chunk.right.append(pair.right &* intVolume)
            index += 1
        }
        end &+= chunk.count
        if !chunk.left.isEmpty { chunks.append(chunk) }
        if end > soundTime &+ Self.ringSamples {
            notices.append(ConsoleNotice("S_RawSamples: overflowed \(end) > \(soundTime)\n", isForDevelopers: true))
        }
    }

    /// Returns one sample's left and right values as id reads them: 16-bit signed, or 8-bit less 128.
    ///
    /// - Parameters:
    ///   - index: The sample's number.
    ///   - width: The bytes in one sample of one channel.
    ///   - channels: 1 or 2.
    ///   - data: The samples.
    /// - Returns: The two values, equal for mono, or `nil` past the end of `data`.
    static func sample(_ index: Int32, width: Int32, channels: Int32, in data: [UInt8]) -> (left: Int32, right: Int32)?
    {
        let first = Int(index) * Int(width * channels)
        guard first >= 0, first + Int(width * channels) <= data.count else { return nil }
        func value(at offset: Int) -> Int32 {
            if width == 2 { return Int32(Int16(bitPattern: UInt16(data[offset]) | UInt16(data[offset + 1]) << 8)) }
            // id's 8-bit stereo case reads signed bytes; mono reads unsigned less 128 (`S_RawSamples`).
            return channels == 2 ? Int32(Int8(bitPattern: data[offset])) : Int32(data[offset]) - 128
        }
        let left = value(at: first)
        return (left, channels == 2 ? value(at: first + Int(width)) : left)
    }

    /// Forgets the samples, as stopping the music did (`s_rawend = 0`).
    public mutating func reset() { end = 0 }

    /// Makes the next samples start at `soundTime`, as a film does when it starts (`s_rawend = s_soundtime`,
    /// `cl_cin.c`).
    ///
    /// ```swift
    /// raw.restart(at: director.clock.soundTime)
    /// ```
    ///
    /// - Parameter soundTime: The card's sound time (`s_soundtime`).
    public mutating func restart(at soundTime: Int32) { end = soundTime }

    /// Returns the chunks added since the last time, in order, and forgets them.
    ///
    /// - Returns: The chunks.
    public mutating func takeChunks() -> [RawChunk] {
        defer { chunks = [] }
        return chunks
    }

    /// Returns what id would have printed for developers since the last time, and forgets it.
    ///
    /// - Returns: The notices.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }
}
