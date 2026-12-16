// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// 12.6: the sound system's console variables and commands, focus, restarts and the output device.
@Suite("Sound controls", .serialized)
struct SoundControlsTests {
    /// A client with a directed sound system attached, over a temporary game folder, and the outputs it made.
    struct Rig {
        /// The client.
        let client: GameClient

        /// Its sound system.
        let sound: DirectedSoundSystem

        /// The clock both read.
        let clock: ManualClock

        /// The modes the sound system made outputs in, in order, and the outputs.
        let made: MadeOutputs
    }

    /// The outputs a sound system made, recorded by its factory.
    final class MadeOutputs {
        /// Each output made, with its mode.
        var outputs: [(mode: SpatialMode, output: RecordingAudioOutput)] = []

        /// The latest output.
        var last: RecordingAudioOutput? { outputs.last?.output }
    }

    /// Returns a client whose sound system records its frames, attached and started.
    ///
    /// - Returns: The rig.
    /// - Throws: An error when the game's folders can't be made.
    static func rig() throws -> Rig {
        let workspace = try TemporaryWorkspace()
        _ = try workspace.makeBaseGame(inFolder: "data", archives: ["pak0.pk3"])
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let clock = ManualClock()
        let made = MadeOutputs()
        let sounds = MusicTests.files
        let makeOutput: (SpatialMode) -> any AudioOutput = { mode in
            let output = RecordingAudioOutput()
            made.outputs.append((mode, output))
            return output
        }
        let sound = DirectedSoundSystem(
            read: { path in sounds[path] }, milliseconds: { clock.now }, makeOutput: makeOutput)
        let client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: CallRecording()), sound: sound)
        try sound.attach(to: client)
        sound.start()
        sound.beginRegistration()
        return Rig(client: client, sound: sound, clock: clock, made: made)
    }

    @Test("id's variables exist with id's defaults, and each frame carries what the console set")
    func variablesReachTheFrame() throws {
        let rig = try Self.rig()
        #expect(rig.client.variables.string("s_volume") == "0.8")
        #expect(rig.client.variables.string("s_musicvolume") == "0.25")
        #expect(rig.client.variables["s_show"]?.flags.contains(.cheat) == true)
        var shell = rig.client
        try shell.executeNow("s_volume 0.3")
        try shell.executeNow("s_doppler 0")
        try shell.executeNow("s_reverbLevel 0.5")
        try shell.executeNow("s_reverbPreset largeHall")
        try shell.executeNow("s_occlusion 0")
        rig.sound.update()
        let settings = try #require(rig.made.last?.frames.last?.settings)
        #expect(
            settings
                == AudioSettings(volume: 0.3, isOcclusionEnabled: false, reverbLevel: 0.5, reverbPreset: .largeHall))
        #expect(rig.made.last?.frames.last?.isDopplerEnabled == false)
        rig.sound.isActive = false
        rig.sound.update()
        #expect(rig.made.last?.frames.last?.settings.isSilenced == true)
    }

    @Test("s_spatialMode waits for snd_restart, which makes a new output and loads every sound into it")
    func restartChangesMode() throws {
        let rig = try Self.rig()
        _ = try rig.sound.register("sound/misc/menu1.wav", isCompressed: false)
        rig.sound.update()
        var shell = rig.client
        try shell.executeNow("s_spatialMode classic")
        #expect(rig.sound.mode == .spatial)
        rig.sound.shutdown()
        rig.sound.start()
        rig.sound.update()
        #expect(rig.made.outputs.map(\.mode) == [.spatial, .classic])
        #expect(rig.made.outputs.first?.output.isShutDown == true)
        #expect(rig.made.last?.loads == [[SoundHandle(0), SoundHandle(1)]])
    }

    @Test("play, music, s_list, s_info and s_stop do what id's did")
    func commands() throws {
        let rig = try Self.rig()
        var shell = rig.client
        _ = rig.client.takeOutput()
        try shell.executeNow("play sound/misc/menu1")
        rig.sound.update()
        #expect(rig.made.last?.frames.last?.commands.count == 1)
        try shell.executeNow("music music/intro")
        #expect(rig.sound.music.playing == "music/intro.wav" && rig.sound.music.loop.isEmpty)
        try shell.executeNow("music")
        #expect(rig.client.takeOutput().hasSuffix("music <musicfile> [loopfile]\n"))
        try shell.executeNow("s_info")
        let information = rig.client.takeOutput()
        #expect(information.contains("    1 stereo\n") && information.contains("22050 speed\n"))
        #expect(information.contains("Background file: \n"))
        try shell.executeNow("s_list")
        let list = rig.client.takeOutput()
        #expect(list.contains("   882[16bit] : sound/misc/menu1.wav[resident ]\n"))
        #expect(list.hasSuffix("Total resident: 982\n"))
        try shell.executeNow("s_stop")
        #expect(rig.sound.music.playing == nil)
    }

    @Test(
        "PHASE gives effects s_volume, silences every group without the focus, and restarts a stopped engine",
        .tags(.audioDevice))
    func outputSettings() throws {
        let output = try PHASEAudioOutput()
        defer { output.shutdown() }
        var frame = PHASESmokeTests.emptyFrame()
        frame.settings.volume = 0.3
        output.play(frame)
        #expect(abs(output.effectsGain - 0.3) < 1e-6)
        frame.settings.isSilenced = true
        output.play(frame)
        #expect(output.isSilenced)
        frame.settings.isSilenced = false
        output.play(frame)
        #expect(!output.isSilenced)
        output.pauseEngineForTesting()
        output.play(frame)
        #expect(output.restartCount == 1)
        #expect(output.isRendering)
    }
}
