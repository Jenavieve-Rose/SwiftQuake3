// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// What the director decided in one client frame, handed to an ``AudioOutput`` to play.
///
/// ``DirectedSoundSystem`` makes one at each update, after the director's own update: the sounds registered since the
/// last frame, the commands in the order they were made, where the listener is, where each playing channel's sound
/// is now, and the looping sounds declared for the frame. A frame is a value, so it can cross to the audio actor.
///
/// ```swift
/// let frame = director.makeFrame()
/// output.play(frame)
/// ```
public struct AudioFrame: Sendable {
    /// A registered sound with its samples, for the output to load (``AudioOutput/load(_:)``).
    public struct NewSound: Sendable {
        /// The sound's number.
        public let handle: SoundHandle

        /// The sound's samples, as decoded from its file or the default sound.
        public let sample: SoundSample

        /// Creates a sound for the output to load.
        ///
        /// - Parameters:
        ///   - handle: The sound's number.
        ///   - sample: Its samples.
        public init(handle: SoundHandle, sample: SoundSample) {
            self.handle = handle
            self.sample = sample
        }
    }

    /// The director's decisions since the last frame, in order.
    public var commands: [AudioCommand] = []

    /// The entity the listener is, whose sounds play unplaced.
    public var listenerEntity: Int32 = 0

    /// Where the listener's head is, in Quake units.
    public var listenerOrigin = Vector3.zero

    /// Which way the listener faces.
    public var listenerAxis = Axis.identity

    /// Where each playing channel's sound is now, by channel number; `nil` for a free channel and for a sound that
    /// follows the listener's entity, which is never placed.
    ///
    /// A sound that follows its entity takes the entity's latest position, and a sound with a fixed origin keeps it,
    /// the listener's own included (``SoundPlacement/listenerFixed(_:)``), which only spatial mode places.
    public var channelOrigins: [Vector3?] = []

    /// The looping sounds declared for this frame, one for each entity at most, in entity order.
    public var loops: [DeclaredLoop] = []

    /// A Boolean value that indicates whether moving loops change rate for Doppler (`s_doppler`).
    public var isDopplerEnabled = true

    /// The streamed samples added since the last frame, in order: the music's and the client's.
    public var rawChunks: [RawChunk] = []

    /// The music's gain, 0 to 1: id's smoothed music volume (``BackgroundTrack/volume``).
    public var musicVolume: Float = 0.5

    /// A Boolean value that indicates whether the music stopped since the last frame, so its queued samples go.
    public var isMusicStopped = false

    /// The world's walls, when a map loaded or went since the last frame.
    public var worldChange: WorldChange?

    /// The volumes and effects the console sets, applied by the output each frame.
    public var settings = AudioSettings()

    /// Creates an empty frame.
    public init() {}
}

/// A type that plays the director's frames: the PHASE output, or a stand-in in tests.
///
/// An output is told everything through ``play(_:)``, once each client frame; it keeps what it needs between frames
/// (loaded sounds, playing events) and ends it all in ``shutdown()``.
///
/// ```swift
/// let output: any AudioOutput = try PHASEAudioOutput()
/// output.play(frame)
/// ```
public protocol AudioOutput: AnyObject {
    /// Loads sounds the registry has decoded, so that later frames can play them.
    ///
    /// ``DirectedSoundSystem`` calls it as each sound is registered, during a map's load as id's `S_RegisterSound`
    /// read its file, and with every registered sound when it starts an output; never from a frame, because loading
    /// into PHASE takes longer than a frame can spare (audit A12.2). A sound loaded again replaces its samples.
    ///
    /// - Parameter sounds: The sounds, in registration order.
    func load(_ sounds: [AudioFrame.NewSound])

    /// Carries out the frame's commands, places the listener and the sounds, and moves the output on by a frame.
    ///
    /// - Parameter frame: The frame.
    func play(_ frame: AudioFrame)

    /// Stops every sound and releases everything the output holds.
    func shutdown()
}

extension SoundDirector {
    /// Returns the frame of decisions made since the last one, with the listener and each playing channel placed,
    /// and forgets the decisions.
    ///
    /// - Returns: The frame.
    public mutating func makeFrame() -> AudioFrame {
        var frame = AudioFrame()
        frame.commands = takeCommands()
        frame.listenerEntity = listenerEntity
        frame.listenerOrigin = listenerOrigin
        frame.listenerAxis = listenerAxis
        frame.channelOrigins = channels.map { channel in
            guard channel.sound != nil, channel.entity != listenerEntity || channel.hasFixedOrigin else { return nil }
            return channel.hasFixedOrigin ? channel.origin : position(of: channel.entity)
        }
        frame.loops = declaredLoops()
        frame.isDopplerEnabled = isDopplerEnabled
        return frame
    }
}

/// The console's settings an output applies each frame: volumes, silence, occlusion and reverb.
public struct AudioSettings: Equatable, Sendable {
    /// The gain of every sound effect, `s_volume`; id mixed music and streamed samples without it.
    public var volume: Float = 0.8

    /// A Boolean value that indicates whether everything is silent, because the game lost the focus.
    public var isSilenced = false

    /// A Boolean value that indicates whether the world's walls block sound, `s_occlusion`; spatial mode only.
    public var isOcclusionEnabled = true

    /// How much of each placed sound goes to the reverb, `s_reverbLevel`: 0 for none, 1 for PHASE's full send.
    public var reverbLevel: Float = 1

    /// The room the reverb sounds like, `s_reverbPreset`.
    public var reverbPreset = ReverbPreset.mediumRoom

    /// Creates settings.
    ///
    /// - Parameters:
    ///   - volume: The gain of the sound effects.
    ///   - isSilenced: Whether everything is silent.
    ///   - isOcclusionEnabled: Whether walls block sound.
    ///   - reverbLevel: The reverb send, 0 to 1.
    ///   - reverbPreset: The reverb's room.
    public init(
        volume: Float = 0.8, isSilenced: Bool = false, isOcclusionEnabled: Bool = true, reverbLevel: Float = 1,
        reverbPreset: ReverbPreset = .mediumRoom
    ) {
        self.volume = volume
        self.isSilenced = isSilenced
        self.isOcclusionEnabled = isOcclusionEnabled
        self.reverbLevel = reverbLevel
        self.reverbPreset = reverbPreset
    }
}

/// A change of the world whose walls block sound.
public enum WorldChange: Equatable, Sendable {
    /// A map loaded: its solid brushes, replacing any earlier map's.
    case load(OccluderGeometry)

    /// The map went: no walls.
    case unload
}
