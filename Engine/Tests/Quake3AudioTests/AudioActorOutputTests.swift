// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@testable import Quake3Audio

/// The audio actor's output (13.8): the calls reach the wrapped output on the audio actor, in order.
@Suite("Audio actor output")
struct AudioActorOutputTests {
    @Test("Loads, frames and the shutdown reach the wrapped output in the order they were made")
    func keepsOrder() async {
        let recording = RecordingAudioOutput()
        let output = AudioActorOutput(wrapping: recording)
        output.load([])
        for time in 1...50 {
            var frame = AudioFrame()
            frame.listenerEntity = Int32(time)
            output.play(frame)
        }
        output.shutdown()
        await withCheckedContinuation { finished in AudioActor.shared.perform { finished.resume() } }
        #expect(recording.loads.count == 1)
        #expect(recording.frames.map(\.listenerEntity) == Array(1...50))
        #expect(recording.isShutDown)
    }
}
