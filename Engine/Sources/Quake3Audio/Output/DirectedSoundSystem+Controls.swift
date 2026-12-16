// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` (`S_Init`, `S_SoundInfo_f`, `S_Play_f`,
// `S_Music_f`, `S_SoundList_f`).
public import Quake3Client
import Quake3Commands
import Quake3Foundation

extension DirectedSoundSystem {
    /// The sound system's console variables: id's from `S_Init`, then the port's own for PHASE (design doc 12.6–12.8).
    ///
    /// id's `s_separation`, `s_khz`, `s_mixahead`, `s_mixPreStep`, `s_show` and `s_testsound` set its software
    /// mixer, which PHASE replaces; they are made so scripts that set them still work, and are otherwise unused.
    /// `s_spatialMode` takes effect at `snd_restart`, since the mixers are made with the output.
    static let controlVariables: [(name: String, value: String, flags: ConsoleVariableFlags)] = [
        ("s_volume", "0.8", .archive), ("s_musicvolume", "0.25", .archive), ("s_separation", "0.5", .archive),
        ("s_doppler", "1", .archive), ("s_khz", "22", .archive), ("s_mixahead", "0.2", .archive),
        ("s_mixPreStep", "0.05", .archive), ("s_show", "0", .cheat), ("s_testsound", "0", .cheat),
        ("s_initsound", "1", []), ("s_spatialMode", SpatialMode.spatial.rawValue, [.archive, .latched]),
        ("s_occlusion", "1", .archive), ("s_reverbLevel", "1", .archive),
        ("s_reverbPreset", ReverbPreset.mediumRoom.rawValue, .archive),
    ]

    /// Makes the sound system's console variables and adds its commands to a client (`S_Init`).
    ///
    /// Afterwards each ``update()`` reads the variables, so a change is heard in the next frame; the client keeps
    /// the sound system, which keeps only a weak reference back. The commands are id's: `play`, `music`, `s_list`,
    /// `s_info` and `s_stop`.
    ///
    /// ```swift
    /// let client = GameClient(files: files, renderer: renderer, sound: sound)
    /// try sound.attach(to: client)
    /// try client.start()
    /// ```
    ///
    /// - Parameter client: The client whose console holds the variables and commands.
    /// - Throws: `EngineError.fatal` when the console has no room for another variable.
    public func attach(to client: GameClient) throws(EngineError) {
        for variable in Self.controlVariables {
            try client.variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
        }
        var shell = client
        shell.addCommand("play") { arguments, client in Self.sound(of: client)?.playSounds(arguments) }
        shell.addCommand("music") { arguments, client in Self.sound(of: client)?.playMusic(arguments, client: client) }
        shell.addCommand("s_list") { _, client in Self.sound(of: client).map { client.print($0.soundList()) } }
        shell.addCommand("s_info") { _, client in Self.sound(of: client).map { client.print($0.information()) } }
        shell.addCommand("s_stop") { _, client in Self.sound(of: client)?.stopAllSounds() }
        self.client = client
    }

    /// Returns a client's sound system if it is a directed one.
    ///
    /// - Parameter client: The client.
    /// - Returns: The sound system, or `nil`.
    static func sound(of client: GameClient) -> DirectedSoundSystem? { client.sound as? DirectedSoundSystem }

    /// Reads the console variables into the director and the frame's settings.
    func readControls() {
        guard let variables = client?.variables else { return }
        volume = variables.number("s_volume")
        musicVolume = variables.number("s_musicvolume")
        director.isDopplerEnabled = variables.integer("s_doppler") != 0
        isOcclusionEnabled = variables.integer("s_occlusion") != 0
        reverbLevel = variables.number("s_reverbLevel")
        reverbPreset = ReverbPreset(variable: variables.string("s_reverbPreset"))
    }

    /// Returns the mode the console asks for, read when the output is made.
    ///
    /// `s_spatialMode` is latched: making it again here applies a value set since the last start, as `Cvar_Get`
    /// does in id's `S_Init`.
    ///
    /// - Returns: `s_spatialMode`'s mode, or the current one with no console.
    func requestedMode() -> SpatialMode {
        guard let client else { return mode }
        _ = try? client.variables.register(
            "s_spatialMode", defaultValue: SpatialMode.spatial.rawValue, flags: [.archive, .latched])
        return SpatialMode(variable: client.variables.string("s_spatialMode"))
    }

    /// Plays each named sound at the listener (`S_Play_f`).
    ///
    /// id's slip is kept: a name without an extension plays the first argument with `.wav` added.
    ///
    /// - Parameter arguments: The command and the sounds' names.
    func playSounds(_ arguments: CommandArguments) {
        for index in 1..<max(1, arguments.count) {
            let name = arguments.tokens[index].contains(".") ? arguments.tokens[index] : arguments.tokens[1] + ".wav"
            guard let handle = try? register(name, isCompressed: false), handle != 0 else { continue }
            startLocalSound(handle, channel: AudioChannel.localSound)
        }
    }

    /// Starts music from the console (`S_Music_f`): one file played once, or an introduction and its loop.
    ///
    /// - Parameters:
    ///   - arguments: The command, the file and maybe the loop.
    ///   - client: The client, for the usage line.
    func playMusic(_ arguments: CommandArguments, client: GameClient) {
        switch arguments.count {
        case 2:
            startBackgroundTrack(introduction: arguments.tokens[1], loop: arguments.tokens[1])
            music.clearLoop()
        case 3: startBackgroundTrack(introduction: arguments.tokens[1], loop: arguments.tokens[2])
        default: client.print("music <musicfile> [loopfile]\n")
        }
    }

    /// Returns id's list of registered sounds (`S_SoundList_f`): each one's length at the mixer's rate, kind and
    /// name, then the total.
    ///
    /// Every sound is 16-bit and resident, since the port never compresses or pages them; id's free-memory line
    /// is left out, as PHASE holds the samples.
    ///
    /// - Returns: The text.
    func soundList() -> String {
        var total = 0
        var text = ""
        for sound in registry.sounds {
            total += sound.mixerLength
            text += "\(String(repeating: " ", count: max(0, 6 - String(sound.mixerLength).count)))"
            text += "\(sound.mixerLength)[16bit] : \(sound.name)[resident ]\n"
        }
        return text + "Total resident: \(total)\n"
    }

    /// Returns id's report on the sound system (`S_SoundInfo_f`), with the output's mode in place of the DMA
    /// buffer's address.
    ///
    /// - Returns: The text.
    func information() -> String {
        var text = "----- Sound Info -----\n"
        guard director.isStarted else { return text + "sound system not started\n----------------------\n" }
        if director.isMuted { text += "sound system is muted\n" }
        func line(_ value: Int32, _ label: String) -> String {
            String(repeating: " ", count: max(0, 5 - String(value).count)) + "\(value) \(label)\n"
        }
        text += line(MixerClock.channels - 1, "stereo") + line(MixerClock.bufferSamples, "samples")
        text += line(16, "samplebits") + line(MixerClock.submissionChunk, "submission_chunk")
        text += line(RawSampleBuffer.mixerRate, "speed")
        text += "PHASE output, \(mode.rawValue) mode\n"
        text += music.playing != nil ? "Background file: \(music.loop)\n" : "No background file.\n"
        return text + "----------------------\n"
    }
}

/// id's entity channel numbers that the sound system itself uses (`soundChannel_t`, `q_shared.h`).
enum AudioChannel {
    /// The channel for menu sounds and the `play` command (`CHAN_LOCAL_SOUND`).
    static let localSound: Int32 = 6
}
