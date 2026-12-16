// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` (`S_StartBackgroundTrack`,
// `S_StopBackgroundTrack`, `S_UpdateBackgroundTrack`, `S_FindWavChunk`).
import Quake3Commands
import Quake3Foundation

/// The music: an introduction, then a loop, read a piece at a time into the streamed samples.
///
/// id opened the WAV file at the start and streamed it, topping the buffer of streamed samples up to 16,384 samples
/// ahead of the card at each update. Here the file is read whole at the start, from the game's files, and handed out
/// in id's pieces of at most 30,000 bytes, so the samples, their mixer times and every message are id's. When the
/// introduction runs out the loop starts in the same update, with no gap; a track without a loop ends.
///
/// ```swift
/// var music = BackgroundTrack()
/// music.start(introduction: "music/sonic1", loop: "music/sonic2", read: read)
/// music.update(raw: &raw, soundTime: director.clock.soundTime, musicVolume: 0.25, read: read)
/// ```
public struct BackgroundTrack: Sendable {
    /// The size of the stack buffer id read the music into on the Mac, in bytes.
    public static let pieceBytes = 30_000

    /// The format, channels, rate and sample width of the playing file (`s_backgroundInfo`).
    public struct Format: Equatable, Sendable {
        /// The WAV format tag; 1 is PCM, the only one that plays.
        public var tag: Int16

        /// The number of channels.
        public var channels: Int32

        /// The rate in hertz.
        public var rate: Int32

        /// The bytes in one sample of one channel.
        public var width: Int32
    }

    /// The name of the file playing, with its extension, or `nil` when no music plays (`s_backgroundFile`).
    public private(set) var playing: String?

    /// The playing file's format.
    public private(set) var format = Format(tag: 0, channels: 0, rate: 0, width: 0)

    /// The loop to play when the file ends, empty for none (`s_backgroundLoop`).
    public private(set) var loop = ""

    /// The playing file's bytes.
    var file: [UInt8] = []

    /// Where the next samples start in ``file``.
    var cursor = 0

    /// The samples left to play in the file (`s_backgroundSamples`).
    var samplesLeft: Int32 = 0

    /// The music volume used for the latest samples, moving a quarter of the way towards twice `s_musicvolume`
    /// each update (`musicVolume`, a static in `S_UpdateBackgroundTrack`).
    public private(set) var volume: Float = 0.5

    /// What id would have printed.
    var notices: [ConsoleNotice] = []

    /// Creates silent music.
    public init() {}

    /// Starts an introduction and sets the loop that follows it (`S_StartBackgroundTrack`).
    ///
    /// An empty introduction changes nothing. A missing or unreadable file stops the music with id's message; the
    /// streamed samples' time is kept, so restarting a track carries on where it was.
    ///
    /// - Parameters:
    ///   - introduction: The introduction's path, `.wav` added if it has no extension.
    ///   - loop: The loop's path, or empty to repeat the introduction.
    ///   - read: Reads a file from the game's files; `nil` for a missing file.
    public mutating func start(
        introduction: String, loop: String, read: (String) throws(MalformedDataError) -> [UInt8]?
    ) {
        let loop = loop.isEmpty ? introduction : loop
        notices.append(ConsoleNotice("S_StartBackgroundTrack( \(introduction), \(loop) )\n", isForDevelopers: true))
        guard !introduction.isEmpty else { return }
        let name = GamePath.adding(
            defaultExtension: ".wav", to: String(introduction.prefix(Int(GamePath.maximumLength) - 5)))
        self.loop = String(loop.prefix(Int(GamePath.maximumLength) - 1))
        playing = nil
        guard let bytes = try? read(name) else {
            return notices.append(ConsoleNotice("^3WARNING: couldn't open music file \(name)\n"))
        }
        file = bytes
        cursor = 12
        guard chunkLength(named: "fmt ") != 0 else { return notices.append(ConsoleNotice("No fmt chunk in \(name)\n")) }
        let tag = Int16(bitPattern: UInt16(truncatingIfNeeded: integer(bytes: 2)))
        let channels = Int32(truncatingIfNeeded: integer(bytes: 2))
        let rate = Int32(truncatingIfNeeded: integer(bytes: 4))
        cursor += 6
        format = Format(
            tag: tag, channels: channels, rate: rate, width: Int32(truncatingIfNeeded: integer(bytes: 2)) / 8)
        guard format.tag == 1 else { return notices.append(ConsoleNotice("Not a microsoft PCM format wav: \(name)\n")) }
        guard (1...2).contains(format.width), (1...2).contains(format.channels) else {
            // id's update would loop forever on samples its mixer can't read: refuse them instead.
            return notices.append(ConsoleNotice("^3WARNING: music file \(name) is not 8- or 16-bit mono or stereo\n"))
        }
        if format.channels != 2 || format.rate != RawSampleBuffer.mixerRate {
            notices.append(ConsoleNotice("^3WARNING: music file \(name) is not 22k stereo\n"))
        }
        let length = chunkLength(named: "data")
        guard length != 0 else { return notices.append(ConsoleNotice("No data chunk in \(name)\n")) }
        samplesLeft = length / (format.width * format.channels)
        playing = name
    }

    /// Stops the music, and forgets the streamed samples if it was playing (`S_StopBackgroundTrack`).
    ///
    /// - Parameter raw: The streamed samples.
    public mutating func stop(raw: inout RawSampleBuffer) {
        guard playing != nil else { return }
        playing = nil
        raw.reset()
    }

    /// Tops the streamed samples up to 16,384 samples ahead of the card (`S_UpdateBackgroundTrack`).
    ///
    /// The samples go in at full volume; ``volume`` is the music's gain for the same update, which the output
    /// applies to the whole music stream. A volume of 0 reads nothing, as in id.
    ///
    /// - Parameters:
    ///   - raw: The streamed samples.
    ///   - soundTime: The card's sound time (`s_soundtime`).
    ///   - musicVolume: `s_musicvolume`.
    ///   - read: Reads a file from the game's files, for the loop.
    public mutating func update(
        raw: inout RawSampleBuffer, soundTime: Int32, musicVolume: Float,
        read: (String) throws(MalformedDataError) -> [UInt8]?
    ) {
        guard playing != nil else { return }
        volume = (volume + musicVolume * 2) / 4
        guard volume > 0 else { return }
        if raw.end < soundTime { raw.end = soundTime }
        while raw.end < soundTime &+ RawSampleBuffer.ringSamples {
            let bufferSamples = RawSampleBuffer.ringSamples - (raw.end - soundTime)
            let frameBytes = format.width * format.channels
            var fileSamples = min(bufferSamples &* format.rate / RawSampleBuffer.mixerRate, samplesLeft)
            var fileBytes = fileSamples * frameBytes
            if fileBytes > Self.pieceBytes {
                fileBytes = Int32(Self.pieceBytes)
                fileSamples = fileBytes / frameBytes
            }
            guard cursor + Int(fileBytes) <= file.count else {
                notices.append(ConsoleNotice("StreamedRead failure on music track\n"))
                return stop(raw: &raw)
            }
            let piece = Array(file[cursor..<cursor + Int(fileBytes)])
            cursor += Int(fileBytes)
            raw.add(
                count: fileSamples, rate: format.rate, width: format.width, channels: format.channels, data: piece,
                volume: 1, stream: .music, soundTime: soundTime)
            samplesLeft -= fileSamples
            guard samplesLeft == 0 else { continue }
            guard !loop.isEmpty else {
                playing = nil
                return
            }
            start(introduction: loop, loop: loop, read: read)
            guard playing != nil else { return }
        }
    }

    /// Forgets the loop, so the playing file ends instead of repeating (`s_backgroundLoop[0] = 0` in `S_Music_f`).
    public mutating func clearLoop() { loop = "" }

    /// Returns what id would have printed since the last time, and forgets it.
    ///
    /// - Returns: The notices.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }

    /// Reads the next chunk's header and returns its length if it has the name given (`S_FindWavChunk`).
    ///
    /// Like id's, it looks only at the next chunk, so a file with another chunk in between doesn't play.
    ///
    /// - Parameter name: The chunk's four-letter name.
    /// - Returns: The chunk's length rounded up to an even number of bytes, or 0 when the chunk has another name,
    ///   a length out of range, or the file ends.
    mutating func chunkLength(named name: String) -> Int32 {
        guard cursor + 8 <= file.count else { return 0 }
        let found = String(gameBytes: file[cursor..<cursor + 4])
        cursor += 4
        let length = Int32(bitPattern: UInt32(truncatingIfNeeded: integer(bytes: 4)))
        guard length >= 0, length <= 0xfff_ffff else { return 0 }
        return found == name ? (length + 1) & ~1 : 0
    }

    /// Reads a little-endian integer and moves past it; bytes past the end read as 0.
    ///
    /// - Parameter count: The integer's size in bytes, 2 or 4.
    /// - Returns: The integer.
    mutating func integer(bytes count: Int) -> UInt32 {
        var value: UInt32 = 0
        for index in 0..<count where cursor + index < file.count {
            value |= UInt32(file[cursor + index]) << (8 * index)
        }
        cursor += count
        return value
    }
}
