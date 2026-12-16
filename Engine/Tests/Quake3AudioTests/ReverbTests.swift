// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.8: reverb and occlusion controls each give the dry sound they promise, and only placed sounds reach the
/// reverb.
@Suite("T12.8: reverb and occlusion controls", .serialized, .tags(.audioDevice))
struct ReverbTests {
    /// Loads a tone into an output and returns a frame that loads the two-room walls and starts the tone placed on channel 95 and local on 94,
    /// with music streaming.
    ///
    /// - Parameters:
    ///   - settings: The console's settings.
    ///   - output: The output, which the tone is loaded into.
    /// - Returns: The frame.
    /// - Throws: The decoder's error if the two-room map is malformed.
    static func frame(_ settings: AudioSettings, loadingInto output: PHASEAudioOutput) throws -> AudioFrame {
        var frame = PHASESmokeTests.emptyFrame()
        frame.settings = settings
        output.load([
            AudioFrame.NewSound(handle: SoundHandle(1), sample: PHASESmokeTests.tone(frequency: 330, seconds: 1))
        ])
        frame.commands = [
            .start(channel: 95, sound: SoundHandle(1), placement: .entity(5)),
            .start(channel: 94, sound: SoundHandle(1), placement: .listener),
        ]
        frame.channelOrigins[95] = Vector3(300, 0, 0)
        frame.worldChange = .load(OccluderGeometry(file: try OccluderTests.twoRooms()))
        frame.rawChunks = [RawChunk(stream: .music, start: 0, left: [0, 0], right: [0, 0])]
        return frame
    }

    @Test("Spatial mode by default: the room, full sends, walls, binaural; local sounds and music stay dry")
    func spatialDefaults() throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        defer { output.shutdown() }
        output.play(try Self.frame(AudioSettings(), loadingInto: output))
        #expect(output.hasReverbRoom && output.spatialMixerReachesReverb && !output.isChannelBased)
        #expect(output.reverbSend(channel: 95) == 1)
        #expect(output.reverbSend(channel: 94) == nil, "a sound at the listener has no way to the reverb")
        #expect(output.reverbSend(stream: .music) == nil, "music has no way to the reverb")
        #expect(output.isOccluding)
    }

    @Test("s_reverbLevel 0 sends nothing to the reverb, at once and for sounds started later")
    func reverbLevelZero() throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        defer { output.shutdown() }
        output.play(try Self.frame(AudioSettings(), loadingInto: output))
        var settings = AudioSettings()
        settings.reverbLevel = 0
        var frame = PHASESmokeTests.emptyFrame()
        frame.settings = settings
        output.play(frame)
        #expect(output.reverbSend(channel: 95) == 0)
        frame.commands = [.start(channel: 93, sound: SoundHandle(1), placement: .entity(6))]
        output.play(frame)
        #expect(output.reverbSend(channel: 93) == 0)
        #expect(output.isOccluding, "the reverb level leaves the walls alone")
    }

    @Test("s_occlusion 0 takes the walls away and 1 brings them back; the reverb is untouched")
    func occlusionOff() throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        defer { output.shutdown() }
        var settings = AudioSettings()
        settings.isOcclusionEnabled = false
        output.play(try Self.frame(settings, loadingInto: output))
        #expect(output.hasWorld && !output.isOccluding)
        #expect(output.reverbSend(channel: 95) == 1 && output.hasReverbRoom)
        var frame = PHASESmokeTests.emptyFrame()
        output.play(frame)
        #expect(output.isOccluding)
        frame.settings.isOcclusionEnabled = false
        output.play(frame)
        #expect(!output.isOccluding)
    }

    @Test("s_spatialMode classic: no reverb, no walls, panned by speaker, whatever the other controls say")
    func classicIsDry() throws {
        let output = try PHASEAudioOutput(mode: .classic)
        defer { output.shutdown() }
        var settings = AudioSettings()
        settings.reverbPreset = .cathedral
        output.play(try Self.frame(settings, loadingInto: output))
        #expect(!output.hasReverbRoom && !output.spatialMixerReachesReverb && output.isChannelBased)
        #expect(output.reverbSend(channel: 95) == nil, "classic placed sounds have no send at all")
        #expect(output.hasWorld && !output.isOccluding)
    }

    @Test("s_reverbPreset picks a different PHASE room for each name; an unknown name is a medium room")
    func presets() throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        defer { output.shutdown() }
        var codes: Set<UInt32> = []
        for preset in ReverbPreset.allCases {
            #expect(ReverbPreset(variable: preset.rawValue.uppercased()) == preset)
            var frame = PHASESmokeTests.emptyFrame()
            frame.settings.reverbPreset = preset
            output.play(frame)
            codes.insert(output.reverbRoomCode)
        }
        #expect(codes.count == ReverbPreset.allCases.count && !codes.contains(0))
        #expect(ReverbPreset(variable: "garage") == .mediumRoom)
    }
}
