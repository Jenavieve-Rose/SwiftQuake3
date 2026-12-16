// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@testable import Quake3Audio

/// An ``AudioOutput`` that keeps every frame it is given, for checking what the sound system hands on.
final class RecordingAudioOutput: AudioOutput {
    /// The frames played, in order.
    var frames: [AudioFrame] = []

    /// A Boolean value that indicates whether the output was shut down.
    var isShutDown = false

    /// The sounds each load gave, in order.
    var loads: [[SoundHandle]] = []

    /// Keeps the numbers of the sounds loaded.
    ///
    /// - Parameter sounds: The sounds.
    func load(_ sounds: [AudioFrame.NewSound]) { loads.append(sounds.map(\.handle)) }

    /// Keeps a frame.
    ///
    /// - Parameter frame: The frame.
    func play(_ frame: AudioFrame) { frames.append(frame) }

    /// Notes that the output was shut down.
    func shutdown() { isShutDown = true }
}

/// The sound system that joins the registry, the director and an output (12.3).
@Suite("Directed sound system")
struct DirectedSoundSystemTests {
    /// Returns a sound system over the registry tests' files, with a clock the test moves.
    ///
    /// - Parameter clock: The engine's clock in milliseconds, read each time the system asks.
    /// - Returns: The system, started and registering, and its output.
    static func system(clock: ManualClock) -> (DirectedSoundSystem, RecordingAudioOutput) {
        let output = RecordingAudioOutput()
        let files = SoundRegistryTests.files
        let sound = DirectedSoundSystem(read: { path in files[path] }, output: output, milliseconds: { clock.now })
        sound.start()
        sound.beginRegistration()
        return (sound, output)
    }

    @Test("A frame carries each new sound once, the commands in order, the listener and where each channel is")
    func framesCarryDecisions() throws {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        let menu = try sound.register("sound/misc/menu1.wav", isCompressed: false)
        sound.respatialize(entity: 0, origin: Vector3(10, 0, 0), axis: .identity, isUnderwater: false)
        sound.updateEntityPosition(entity: 5, origin: Vector3(300, 40, 0))
        sound.startSound(menu, at: nil, entity: 5, channel: 1)
        sound.startSound(menu, at: Vector3(-64, 0, 8), entity: 6, channel: 1)
        sound.startLocalSound(menu, channel: 6)
        sound.update()
        let frame = try #require(output.frames.last)
        #expect(Array(output.loads.joined()) == [SoundHandle(0), SoundHandle(1)])
        #expect(
            frame.commands == [
                .start(channel: 95, sound: SoundHandle(menu), placement: .entity(5)),
                .start(channel: 94, sound: SoundHandle(menu), placement: .fixed(Vector3(-64, 0, 8))),
                .start(channel: 93, sound: SoundHandle(menu), placement: .listener),
            ])
        #expect(frame.listenerOrigin == Vector3(10, 0, 0))
        #expect(frame.channelOrigins[95] == Vector3(300, 40, 0))
        #expect(frame.channelOrigins[94] == Vector3(-64, 0, 8))
        #expect(frame.channelOrigins[93] == nil)
        sound.updateEntityPosition(entity: 5, origin: Vector3(320, 40, 0))
        sound.update()
        let next = try #require(output.frames.last)
        #expect(next.commands.isEmpty)
        #expect(next.channelOrigins[95] == Vector3(320, 40, 0))
    }

    @Test("Channels are released once the card's clock has played them, in the Mac's chunks")
    func releaseFollowsClock() throws {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        // 441 samples at 11,025 Hz: 882 at the mixer's rate, 40 milliseconds.
        let menu = try sound.register("sound/misc/menu1.wav", isCompressed: false)
        sound.startLocalSound(menu, channel: 6)
        sound.update()
        // The card has played no whole chunk yet: the channel starts at painted time 8,192 and plays to 9,074.
        clock.now = 100
        sound.update()
        #expect(output.frames.last?.commands == [])
        // 0.5 seconds is 22,050 samples, two whole chunks: sound time 8,192, painted to 16,384.
        clock.now = 500
        sound.update()
        #expect(output.frames.last?.commands == [.release(channel: 95)])
    }

    @Test("An entity out of range stops the level when the call returns, as id's Com_Error did")
    func badEntityIsKept() throws {
        let clock = ManualClock()
        let (sound, _) = Self.system(clock: clock)
        let menu = try sound.register("sound/misc/menu1.wav", isCompressed: false)
        sound.startSound(menu, at: nil, entity: 1025, channel: 1)
        #expect(sound.takeError() == .drop("S_StartSound: bad entitynum 1025"))
        #expect(sound.takeError() == nil)
        sound.updateEntityPosition(entity: -1, origin: .zero)
        #expect(sound.takeError() == .drop("S_UpdateEntityPosition: bad entitynum -1"))
    }

    @Test("Missing sounds print their warning; developer messages only with developer on; shutdown reaches the output")
    func outputAndShutdown() throws {
        let clock = ManualClock()
        let (sound, output) = Self.system(clock: clock)
        #expect(try sound.register("sound/misc/none.wav", isCompressed: false) == 0)
        #expect(sound.takeOutput() == "^3WARNING: could not find sound/misc/none.wav - using default\n")
        _ = try sound.register("sound/misc/eight.wav", isCompressed: false)
        #expect(sound.takeOutput().isEmpty)
        sound.showsDeveloperMessages = true
        _ = try sound.register("sound/misc/menu2.wav", isCompressed: false)
        #expect(!sound.takeOutput().isEmpty)
        sound.shutdown()
        #expect(output.isShutDown)
    }
}

/// A clock the test sets by hand.
final class ManualClock {
    /// The time in milliseconds.
    var now: Int32 = 0
}
