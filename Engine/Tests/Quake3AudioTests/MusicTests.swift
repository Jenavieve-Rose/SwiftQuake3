// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.5: music from its introduction into its loop, and the client's raw samples, in order and without gaps.
@Suite("T12.5: music and raw streams")
struct MusicTests {
    /// Returns a 16-bit stereo WAV file whose samples count up from `first`, the right channel the left negated.
    ///
    /// - Parameters:
    ///   - frames: The samples of each channel.
    ///   - first: The first left sample.
    ///   - rate: The rate in hertz.
    /// - Returns: The file's bytes.
    static func ramp(frames: Int, first: Int, rate: Int = 22_050) -> [UInt8] {
        var file = SoundRegistryTests.wave(rate: rate, channels: 2, width: 2, frames: frames)
        let header = file.count - frames * 4
        for frame in 0..<frames {
            let left = Int16(truncatingIfNeeded: first + frame)
            for (offset, value) in [(0, left), (2, 0 &- left)] {
                let bits = UInt16(bitPattern: value)
                file[header + frame * 4 + offset] = UInt8(truncatingIfNeeded: bits)
                file[header + frame * 4 + offset + 1] = UInt8(truncatingIfNeeded: bits >> 8)
            }
        }
        return file
    }

    /// The music files: a 30,000-sample introduction counting from 0 and a 20,000-sample loop counting from 1,000.
    static let files: [String: [UInt8]] = [
        "music/intro.wav": ramp(frames: 30_000, first: 0), "music/loop.wav": ramp(frames: 20_000, first: 1_000),
        "music/mono.wav": SoundRegistryTests.wave(rate: 11_025, channels: 1, width: 2, frames: 500),
        "music/short.wav": Array(ramp(frames: 1_000, first: 0).dropLast(400)),
    ].merging(SoundRegistryTests.files) { music, _ in music }

    /// Returns a started sound system over the music files, with a clock the test moves.
    ///
    /// - Parameter clock: The engine's clock.
    /// - Returns: The system and its recording output.
    static func system(clock: ManualClock) -> (DirectedSoundSystem, RecordingAudioOutput) {
        let output = RecordingAudioOutput()
        let files = Self.files
        let sound = DirectedSoundSystem(read: { path in files[path] }, output: output, milliseconds: { clock.now })
        sound.start()
        sound.beginRegistration()
        return (sound, output)
    }

    /// Returns one stream's chunks from every frame, in order.
    ///
    /// - Parameters:
    ///   - stream: The stream.
    ///   - output: The recording output.
    /// - Returns: The chunks.
    static func chunks(_ stream: RawStream, in output: RecordingAudioOutput) -> [RawChunk] {
        output.frames.flatMap(\.rawChunks).filter { $0.stream == stream }
    }

    @Test("The introduction runs into its loop and the loop into itself with no gap, every sample in order")
    func introductionThenLoop() throws {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        sound.startBackgroundTrack(introduction: "music/intro", loop: "music/loop")
        for step in 0...100 {
            clock.now = Int32(step * 50)
            sound.update()
        }
        let chunks = Self.chunks(.music, in: output)
        #expect(chunks.first?.start == 0)
        for (earlier, later) in zip(chunks, chunks.dropFirst()) {
            #expect(later.start == earlier.end, "a gap or an overlap at \(earlier.end)")
        }
        let left = chunks.flatMap(\.left)
        let expected = (0..<30_000).map(Int32.init) + (0..<4).flatMap { _ in (1_000..<21_000).map(Int32.init) }
        #expect(left.count >= 30_000 + 20_000 * 4)
        #expect(Array(left.prefix(expected.count)) == expected.map { $0 * 256 })
        #expect(chunks.flatMap(\.right).prefix(10) == ArraySlice((0..<10).map { -$0 * 256 }))
        #expect(chunks.allSatisfy { $0.count <= 7_500 }, "id read at most 30,000 bytes at a time")
        let last = try #require(chunks.last)
        #expect(last.end >= sound.director.clock.soundTime + RawSampleBuffer.ringSamples)
        #expect(abs(sound.music.volume - 0.25 * 2 / 3) < 1e-6, "id's smoothing settles at two thirds")
        #expect(output.frames.last?.musicVolume == sound.music.volume)
        #expect(sound.takeOutput().isEmpty)
    }

    @Test("A track with no loop repeats itself; music volume 0 only fades; a short file stops with id's message")
    func endsAndVolume() {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        sound.musicVolume = 0
        sound.startBackgroundTrack(introduction: "music/loop", loop: "")
        sound.update()
        #expect(sound.music.volume == 0.125, "id's smoothing quarters the volume and never reaches 0")
        for step in 1...3 {
            clock.now = Int32(step * 500)
            sound.update()
        }
        let left = Self.chunks(.music, in: output).flatMap(\.left)
        #expect(left.count >= 20_000 && left[20_000] == 1_000 * 256)
        sound.startBackgroundTrack(introduction: "music/short", loop: "")
        // Music is read before the clock moves, so the second update reads the new file.
        clock.now = 4_000
        sound.update()
        sound.update()
        #expect(sound.music.playing == nil)
        #expect(sound.takeOutput() == "StreamedRead failure on music track\n")
    }

    @Test("id's warnings: a missing file, and a file that is not 22 kHz stereo, which still plays")
    func warnings() {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        sound.startBackgroundTrack(introduction: "music/none", loop: "")
        #expect(sound.takeOutput() == "^3WARNING: couldn't open music file music/none.wav\n")
        sound.startBackgroundTrack(introduction: "music/mono.wav", loop: "")
        #expect(sound.takeOutput() == "^3WARNING: music file music/mono.wav is not 22k stereo\n")
        sound.update()
        let music = Self.chunks(.music, in: output)
        #expect(music.first?.count == 1_000, "500 samples at 11,025 Hz are 1,000 at the mixer's rate")
    }

    @Test("Raw samples are resampled as id stepped through them, in order, and never start before the card")
    func rawSamplesInOrder() {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        let stereo: [UInt8] = [1, 0, 2, 0, 3, 0, 4, 0]
        sound.playRawSamples(count: 2, rate: 22_050, width: 2, channels: 2, data: stereo, volume: 1)
        let mono: [UInt8] = [10, 0, 20, 0]
        sound.playRawSamples(count: 2, rate: 11_025, width: 2, channels: 1, data: mono, volume: 0.5)
        let eight: [UInt8] = [129, 0, 130, 0]
        sound.playRawSamples(count: 4, rate: 44_100, width: 1, channels: 1, data: eight, volume: 1)
        sound.update()
        let chunks = Self.chunks(.cinematic, in: output)
        #expect(chunks.map(\.start) == [0, 2, 6])
        #expect(chunks.map(\.left) == [[256, 768], [1280, 1280, 2560, 2560], [65_536, 131_072]])
        #expect(chunks[0].right == [512, 1024])
        clock.now = 1_000
        sound.update()
        sound.playRawSamples(count: 1, rate: 22_050, width: 2, channels: 1, data: [5, 0], volume: 1)
        sound.update()
        let late = Self.chunks(.cinematic, in: output).last
        #expect(late?.start == sound.director.clock.soundTime)
    }

    @Test("Stopping the music or everything drops what is queued; nothing streams while muted")
    func stopping() {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        sound.startBackgroundTrack(introduction: "music/intro", loop: "music/loop")
        sound.update()
        sound.stopBackgroundTrack()
        #expect(sound.raw.end == 0)
        sound.update()
        #expect(output.frames.last?.isMusicStopped == true)
        sound.update()
        #expect(output.frames.last?.isMusicStopped == false)
        sound.startBackgroundTrack(introduction: "music/intro", loop: "music/loop")
        sound.stopAllSounds()
        sound.update()
        #expect(output.frames.last?.commands.contains(.stopAll) == true)
        #expect(sound.music.playing == nil)
        sound.disable()
        sound.playRawSamples(count: 1, rate: 22_050, width: 2, channels: 1, data: [5, 0], volume: 1)
        sound.startBackgroundTrack(introduction: "music/intro", loop: "")
        sound.update()
        #expect(output.frames.last?.rawChunks.isEmpty == true)
    }

    @Test("PHASE queues each stream's samples on its own push stream and gives the music its gain", .tags(.audioDevice))
    func streamsOnPHASE() throws {
        let output = try PHASEAudioOutput()
        defer { output.shutdown() }
        var frame = PHASESmokeTests.emptyFrame()
        frame.musicVolume = 0.2
        frame.rawChunks = [
            RawChunk(
                stream: .music, start: 0, left: Array(repeating: 1_000, count: 4_000),
                right: Array(repeating: 0, count: 4_000)),
            RawChunk(
                stream: .music, start: 4_000, left: Array(repeating: 0, count: 1_000),
                right: Array(repeating: 0, count: 1_000)),
            RawChunk(stream: .cinematic, start: 0, left: [1, 2], right: [3, 4]),
        ]
        output.play(frame)
        #expect(output.queuedSamples(on: .music) == 5_000)
        #expect(output.queuedSamples(on: .cinematic) == 2)
        #expect(abs(output.musicGain - 0.2) < 1e-6)
        var stopped = PHASESmokeTests.emptyFrame()
        stopped.isMusicStopped = true
        output.play(stopped)
        #expect(output.queuedSamples(on: .music) == nil)
        #expect(output.queuedSamples(on: .cinematic) == 2)
        var all = PHASESmokeTests.emptyFrame()
        all.commands = [.stopAll]
        output.play(all)
        #expect(output.queuedSamples(on: .cinematic) == nil)
    }
}
