// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.6: PHASE starts, plays one placed and one local sound, stops them and shuts down.
@Suite("T12.6: PHASE smoke test", .tags(.audioDevice), .serialized)
struct PHASESmokeTests {
    /// Returns a mono tone at the mixer's rate.
    ///
    /// - Parameters:
    ///   - frequency: The tone's pitch in hertz.
    ///   - seconds: How long it lasts.
    /// - Returns: The samples, at a quarter of full scale.
    static func tone(frequency: Double, seconds: Double) -> SoundSample {
        let rate = SoundRegistry.mixerRate
        let samples = (0..<Int(Double(rate) * seconds)).map { index in
            Int16(8000 * sin(2 * Double.pi * frequency * Double(index) / Double(rate)))
        }
        return SoundSample(sampleRate: rate, channelCount: 1, samples: samples)
    }

    /// Returns a frame that only places the listener at the origin, facing along x.
    ///
    /// - Returns: The frame, with every channel free.
    static func emptyFrame() -> AudioFrame {
        var frame = AudioFrame()
        frame.channelOrigins = Array(repeating: nil, count: SoundDirector.channelCount)
        return frame
    }

    @Test("One placed and one local sound start, play over several frames, and stop with everything")
    func placedAndLocal() async throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        var frame = Self.emptyFrame()
        output.load([
            AudioFrame.NewSound(handle: SoundHandle(0), sample: Self.tone(frequency: 440, seconds: 1)),
            AudioFrame.NewSound(handle: SoundHandle(1), sample: Self.tone(frequency: 660, seconds: 1)),
        ])
        frame.commands = [
            .start(channel: 95, sound: SoundHandle(0), placement: .entity(5)),
            .start(channel: 94, sound: SoundHandle(1), placement: .listener),
        ]
        frame.channelOrigins[95] = Vector3(200, 100, 0)
        output.play(frame)
        #expect(output.loadedSoundCount == 2)
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(50))
            output.play(Self.emptyFrame())
        }
        #expect(output.isPlaying(channel: 95))
        #expect(output.isPlaying(channel: 94))
        var stop = Self.emptyFrame()
        stop.commands = [.stopAll]
        output.play(stop)
        #expect(!output.isPlaying(channel: 95))
        #expect(!output.isPlaying(channel: 94))
        output.shutdown()
        #expect(output.loadedSoundCount == 0)
    }

    @Test("Shutdown releases every asset, source, loop, stream and wall PHASE held (A12.3)")
    func shutdownReleasesEverything() throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        var frame = try ReverbTests.frame(AudioSettings(), loadingInto: output)
        frame.loops = [LoopTests.loop(7, 1), LoopTests.loop(8, 1, isReal: true)]
        output.play(frame)
        output.play(Self.emptyFrame())
        #expect(output.heldAssets(for: [SoundHandle(1)]).count == 7)
        #expect(output.sceneObjectCount > SoundDirector.channelCount)
        output.shutdown()
        #expect(output.heldAssets(for: [SoundHandle(1)]).isEmpty)
        #expect(output.sceneObjectCount == 0)
        #expect(output.loadedSoundCount == 0 && !output.isRendering)
    }

    @Test("Classic mode starts too, and a sound that never loaded leaves its channel silent")
    func classicAndMissing() throws {
        let output = try PHASEAudioOutput(mode: .classic)
        var frame = Self.emptyFrame()
        frame.commands = [.start(channel: 10, sound: SoundHandle(7), placement: .fixed(Vector3(0, 64, 0)))]
        output.play(frame)
        #expect(!output.isPlaying(channel: 10))
        output.shutdown()
    }
}
