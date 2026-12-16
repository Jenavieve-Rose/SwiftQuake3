// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`RllSetupTable`,
// `RllDecodeMonoToStereo`, `RllDecodeStereoToStereo`).

/// The samples of one sound chunk of a film, as `cl_cin.c` hands them to the sound system (`S_RawSamples`).
///
/// The rate is always 22,050 Hz and every sample 16 bits. A ``RoQDecoder`` makes one for each sound chunk of a film
/// that isn't silent.
///
/// ```swift
/// sound.playRawSamples(
///     count: samples.count, rate: RoQSamples.rate, width: 2, channels: samples.channels, data: samples.data,
///     volume: 1)
/// ```
public struct RoQSamples: Equatable, Sendable {
    /// The rate id gives every film's sound, in samples a second.
    public static let rate: Int32 = 22_050

    /// The number of samples of each channel.
    public var count: Int32

    /// The number of channels id announces: 2 for a stereo chunk, and 1 for a mono one.
    ///
    /// id decodes a mono chunk to two channels but announces one, so only the first half of what it decoded
    /// plays, two samples to each it meant (`ZA_SOUND_MONO`). ``data`` holds what is announced.
    public var channels: Int32

    /// The samples, 16-bit little-endian, channels taking turns: `count * channels * 2` bytes.
    public var data: [UInt8]
}

/// id's DPCM sound of films (`RllSetupTable` and the `RllDecode` functions).
///
/// Each byte of a chunk is a step: its low seven bits squared, negative when its top bit is set, added to the last
/// sample and kept to 16 bits. The chunk's argument gives the first sample of each channel. Only the two decoders
/// `RoQInterrupt` calls are here.
///
/// ```swift
/// let samples = RoQAudio.monoToStereo(chunk, flags: 0x8000, squares: squares)
/// ```
enum RoQAudio {
    /// The step of each byte (`sqrTable`): the low seven bits squared, negated when the top bit is set.
    static let squares: [Int16] = (0..<256).map { index in
        let square = Int16((index & 127) * (index & 127))
        return index < 128 ? square : -square
    }

    /// Returns a mono chunk's samples, each written to both channels (`RllDecodeMonoToStereo`).
    ///
    /// - Parameters:
    ///   - steps: The chunk's bytes.
    ///   - flags: The chunk's argument, the sample before the first, read as unsigned.
    ///   - square: Returns the step of a byte; id's table can be overwritten (``RoQWorkspace/square(_:)``).
    /// - Returns: Two samples for each byte, the same in both channels.
    static func monoToStereo(_ steps: [UInt8], flags: UInt16, square: (UInt8) -> Int16) -> [Int16] {
        var previous = Int(flags)
        var samples: [Int16] = []
        samples.reserveCapacity(steps.count * 2)
        for step in steps {
            let sample = Int16(truncatingIfNeeded: previous + Int(square(step)))
            previous = Int(sample)
            samples.append(sample)
            samples.append(sample)
        }
        return samples
    }

    /// Returns a stereo chunk's samples (`RllDecodeStereoToStereo`).
    ///
    /// The bytes alternate left and right. id reads them two at a time while its count is below the chunk's size,
    /// so an odd size reads one byte past the chunk; `steps` has that byte.
    ///
    /// - Parameters:
    ///   - steps: The chunk's bytes and, for an odd size, the byte after it.
    ///   - size: The chunk's size in bytes.
    ///   - flags: The chunk's argument: its high byte starts the left channel and its low byte the right, each as
    ///     the top byte of a sample.
    ///   - square: Returns the step of a byte.
    /// - Returns: The samples, left and right taking turns: `size` rounded up to an even number.
    static func stereoToStereo(_ steps: [UInt8], size: Int, flags: UInt16, square: (UInt8) -> Int16) -> [Int16] {
        var left = Int(flags & 0xFF00)
        var right = Int(flags & 0x00FF) << 8
        var samples: [Int16] = []
        samples.reserveCapacity(size + 1)
        var index = 0
        while index < size {
            let leftSample = Int16(truncatingIfNeeded: left + Int(square(steps[index])))
            let rightSample = Int16(truncatingIfNeeded: right + Int(square(steps[index + 1])))
            left = Int(leftSample)
            right = Int(rightSample)
            samples.append(leftSample)
            samples.append(rightSample)
            index += 2
        }
        return samples
    }

    /// Returns samples as the little-endian bytes the sound system takes.
    ///
    /// - Parameters:
    ///   - samples: The samples.
    ///   - count: How many of them to keep, from the first.
    /// - Returns: Two bytes for each kept sample, low byte first.
    static func bytes(of samples: [Int16], count: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(count * 2)
        for sample in samples.prefix(count) {
            let bits = UInt16(bitPattern: sample)
            bytes.append(UInt8(truncatingIfNeeded: bits))
            bytes.append(UInt8(truncatingIfNeeded: bits >> 8))
        }
        return bytes
    }
}
