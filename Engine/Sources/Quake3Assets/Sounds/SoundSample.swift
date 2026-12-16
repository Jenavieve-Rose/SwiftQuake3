// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A recorded sound (`GetWavinfo`, `ResampleSfx`, `snd_mem.c`).
///
/// The game's sounds and music are RIFF files of plain samples. Those of 8 bits are widened to 16, and the rate
/// stays what it is in the file: the audio engine converts it. Effects have one channel and music has two.
///
/// ```swift
/// let sound = try SoundSample(contents: bytes, file: "sound/items/respawn1.wav")
/// let seconds = Double(sound.frameCount) / Double(sound.sampleRate)
/// ```
public struct SoundSample: Equatable, Sendable {
    /// The number of samples of each channel in a second.
    public let sampleRate: Int

    /// The number of channels, 1 or 2.
    public let channelCount: Int

    /// The samples.
    ///
    /// With two channels, left and right take turns.
    public let samples: [Int16]

    /// The bytes of each sample in the file, 1 or 2; 8-bit samples are widened to 16 when decoded.
    public let fileSampleWidth: Int

    /// The number of samples of each channel.
    public var frameCount: Int { samples.count / channelCount }

    /// Creates a sound from samples already decoded.
    ///
    /// - Parameters:
    ///   - sampleRate: The samples of each channel in a second.
    ///   - channelCount: The channels, 1 or 2.
    ///   - samples: The samples, channels taking turns.
    ///   - fileSampleWidth: The bytes of each sample in the file they came from, 2 unless it was 8-bit.
    public init(sampleRate: Int, channelCount: Int, samples: [Int16], fileSampleWidth: Int = 2) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.samples = samples
        self.fileSampleWidth = fileSampleWidth
    }

    /// Decodes a sound.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the file isn't plain samples of 8 or 16 bits in one or two channels, or
    ///   when a part is missing or cut short.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        let whole = BinaryReader(contents, file: file)
        var riff = try Self.chunk("RIFF", in: whole)
        guard riff.remaining >= 4, try riff.readText(width: 4) == "WAVE" else {
            throw whole.malformed("Missing RIFF/WAVE chunks")
        }
        // id looks for the rest after the first twelve bytes of `RIFF`, to the end of the file.
        let body = try whole.section("", at: riff.offset, count: contents.count - riff.offset)
        var format = try Self.chunk("fmt ", in: body)
        let formatStart = format
        guard try format.read(Int16.self) == 1 else { throw formatStart.malformed("Microsoft PCM format only") }
        let channelCount = Int(try format.read(UInt16.self))
        let sampleRate = Int(try format.read(Int32.self))
        try format.skip(6)
        let width = Int(try format.read(UInt16.self)) / 8
        guard (1...2).contains(channelCount), (1...2).contains(width), sampleRate > 0 else {
            throw formatStart.malformed("\(channelCount) channels of \(width) bytes at \(sampleRate) Hz")
        }
        var data = try Self.chunk("data", in: body)
        let bytes = try data.readBytes(data.remaining / (width * channelCount) * width * channelCount)
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        fileSampleWidth = width
        samples =
            width == 1
            ? bytes.map { (Int16($0) - 128) << 8 }
            : stride(from: 0, to: bytes.count, by: 2).map { index in
                Int16(bitPattern: UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8)
            }
    }

    /// Finds a part of a RIFF file by its name (`FindChunk`).
    ///
    /// Each part is a name of four bytes, a length and the data, filled up to an even length.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - reader: A reader at its start, which is the first part.
    /// - Returns: A reader at the part's data.
    /// - Throws: `MalformedDataError` when there is no such part, or when it is longer than the file.
    private static func chunk(_ name: String, in reader: BinaryReader) throws(MalformedDataError) -> BinaryReader {
        let label = name == "fmt " ? "fmt" : name
        var position = reader
        while position.remaining >= 8 {
            let found = try position.readText(width: 4)
            let length = Int(try position.read(Int32.self))
            guard length >= 0 else { break }
            if found == name {
                // Some programs leave `RIFF` a length that is too large. id never looks at it.
                let count = name == "RIFF" ? min(length, position.remaining) : length
                return try reader.section(label, at: position.offset - reader.offset, count: count)
            }
            guard length + length % 2 <= position.remaining else { break }
            try position.skip(length + length % 2)
        }
        throw reader.malformed(name == "RIFF" ? "Missing RIFF/WAVE chunks" : "Missing \(label) chunk")
    }
}
