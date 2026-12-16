// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c`: the entry points of `snd_public.h`.
import Quake3Assets
public import Quake3Client
import Quake3Commands
public import Quake3Foundation

/// The client's sound system: id's sound rules in a ``SoundDirector`` and a ``SoundRegistry``, played by an
/// ``AudioOutput``.
///
/// Each call of `snd_public.h` goes to the registry or the director at once, as id's did. The director's decisions
/// wait for ``update()``, which the client makes once a frame: it moves the director's mixer clock on, then hands the
/// output an ``AudioFrame`` with the frame's new sounds, commands and positions. The sound card's position comes
/// from the engine's clock, in the Mac's chunks.
///
/// ```swift
/// let sound = DirectedSoundSystem(
///     read: { path in try files.contents(of: path) }, milliseconds: { host.milliseconds },
///     makeOutput: { mode in try PHASEAudioOutput(mode: mode) })
/// let client = GameClient(files: files, renderer: renderer, sound: sound)
/// try sound.attach(to: client)
/// try client.start()
/// ```
public final class DirectedSoundSystem: SoundSystem {
    /// The sounds, numbered as id numbers them.
    public internal(set) var registry: SoundRegistry

    /// id's rules for which sound plays on which channel.
    public internal(set) var director = SoundDirector()

    /// What plays the director's frames, or `nil` while the sound system is stopped.
    var output: (any AudioOutput)?

    /// Makes an output for a mode, each time the sound system starts.
    let makeOutput: (SpatialMode) throws(EngineError) -> any AudioOutput

    /// The mode of the output playing.
    public private(set) var mode = SpatialMode.spatial

    /// The client whose console variables set the sound, once ``attach(to:)`` is called.
    weak var client: GameClient?

    /// The gain of the sound effects, `s_volume`.
    public var volume: Float = 0.8

    /// A Boolean value that indicates whether the world's walls block sound, `s_occlusion`.
    public var isOcclusionEnabled = true

    /// How much of each placed sound goes to the reverb, `s_reverbLevel`.
    public var reverbLevel: Float = 1

    /// The room the reverb sounds like, `s_reverbPreset`.
    public var reverbPreset = ReverbPreset.mediumRoom

    /// A Boolean value that indicates whether the game has the focus; everything is silent while it hasn't.
    public var isActive = true

    /// The engine's clock in milliseconds (`Com_Milliseconds`).
    let milliseconds: () -> Int32

    /// The engine's time when the sound system started, from which the card's position is counted.
    var startTime: Int32 = 0

    /// The client frames finished since the start (`cls.framecount`), counted by ``update()``.
    var frame: Int32 = 0

    /// A Boolean value that indicates whether messages for developers are printed (`developer`).
    public var showsDeveloperMessages = false

    /// The error a call stopped with, waiting for ``takeError()``.
    var error: EngineError?

    /// Reads a file from the game's files, for the music.
    let read: @Sendable (String) throws(MalformedDataError) -> [UInt8]?

    /// The streamed samples: the music's and the client's (`s_rawsamples`).
    public internal(set) var raw = RawSampleBuffer()

    /// The music.
    public internal(set) var music = BackgroundTrack()

    /// The change of map waiting for the next frame.
    var worldChange: WorldChange?

    /// The loaded map's walls, sent again to a new output after a restart.
    var loaded: OccluderGeometry?

    /// What the sound system itself printed, such as an output that didn't start.
    var failures: [ConsoleNotice] = []

    /// The music's volume, `s_musicvolume`: 0.25 until the console sets it.
    public var musicVolume: Float = 0.25

    /// A Boolean value that indicates whether the music stopped since the last frame, so the output drops what it
    /// has queued.
    var isMusicStopped = false

    /// Creates a sound system that has not started, whose output is made when it starts.
    ///
    /// - Parameters:
    ///   - read: Reads a sound file from the game's files, as ``SoundRegistry`` does.
    ///   - milliseconds: Returns the engine's clock in milliseconds.
    ///   - makeOutput: Makes an output for a mode; called at each start, after the last output shut down.
    public init(
        read: @escaping @Sendable (String) throws(MalformedDataError) -> [UInt8]?,
        milliseconds: @escaping () -> Int32,
        makeOutput: @escaping (SpatialMode) throws(EngineError) -> any AudioOutput
    ) {
        registry = SoundRegistry(read: read)
        self.read = read
        self.makeOutput = makeOutput
        self.milliseconds = milliseconds
    }

    /// Creates a sound system that has not started and plays through the output given, every time it starts.
    ///
    /// - Parameters:
    ///   - read: Reads a sound file from the game's files, as ``SoundRegistry`` does.
    ///   - output: What plays the director's frames.
    ///   - milliseconds: Returns the engine's clock in milliseconds.
    public convenience init(
        read: @escaping @Sendable (String) throws(MalformedDataError) -> [UInt8]?, output: any AudioOutput,
        milliseconds: @escaping () -> Int32
    ) {
        self.init(read: read, milliseconds: milliseconds) { _ in output }
    }

    /// Makes the output in the mode `s_spatialMode` asks for, and starts the director and the card's clock
    /// (`S_Init`).
    ///
    /// An output that can't be made leaves the sound system silent with a warning, as id carried on when its
    /// sound card didn't start. Sounds registered before a restart load into the new output here, before any frame.
    public func start() {
        mode = requestedMode()
        do {
            let made = try makeOutput(mode)
            output = made
            _ = registry.takePendingSounds()
            made.load(registry.sounds.indices.map { index in newSound(SoundHandle(Int32(index))) })
            if let loaded { worldChange = .load(loaded) }
        } catch {
            output = nil
            failures.append(ConsoleNotice("^3WARNING: sound did not start: \(error)\n"))
        }
        director.start()
        startTime = milliseconds()
    }

    /// Stops the director and shuts the output down (`S_Shutdown`).
    public func shutdown() {
        director.shutdown()
        output?.shutdown()
        output = nil
    }

    /// Starts a sound on one of an entity's channels, by id's rules (`S_StartSound`).
    ///
    /// An entity out of range is kept for ``takeError()``.
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - origin: Where it plays, or `nil` to follow the entity.
    ///   - entity: The entity it belongs to.
    ///   - channel: The entity's channel.
    public func startSound(_ sound: Int32, at origin: Vector3?, entity: Int32, channel: Int32) {
        do {
            try director.startSound(
                SoundHandle(sound), at: origin, entity: entity, channel: channel, milliseconds: milliseconds(),
                registry: registry)
        } catch { self.error = error }
    }

    /// Plays a sound at the listener (`S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: The listener's channel for it.
    public func startLocalSound(_ sound: Int32, channel: Int32) {
        do {
            try director.startLocalSound(
                SoundHandle(sound), channel: channel, milliseconds: milliseconds(), registry: registry)
        } catch { self.error = error }
    }

    /// Stops the music, every sound and every loop (`S_StopAllSounds`).
    public func stopAllSounds() {
        guard director.isStarted else { return }
        stopBackgroundTrack()
        clearBuffer()
    }

    /// Stops the frame's ordinary loops, or every loop (`S_ClearLoopingSounds`).
    ///
    /// - Parameter isKillingAll: Whether real loops stop too.
    public func clearLoopingSounds(killingAll isKillingAll: Bool) {
        director.clearLoopingSounds(killingAll: isKillingAll)
    }

    /// Declares an entity's looping sound (`S_AddLoopingSound`, or `S_AddRealLoopingSound` for a real one).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - entity: The entity.
    ///   - origin: Where it is.
    ///   - velocity: How fast it moves, in units a second.
    ///   - isReal: Whether it plays until stopped rather than for this frame.
    public func addLoopingSound(_ sound: Int32, entity: Int32, origin: Vector3, velocity: Vector3, isReal: Bool) {
        if isReal {
            director.addRealLoopingSound(
                SoundHandle(sound), entity: entity, origin: origin, velocity: velocity, registry: registry)
        } else {
            director.addLoopingSound(
                SoundHandle(sound), entity: entity, origin: origin, velocity: velocity, frame: frame,
                registry: registry)
        }
    }

    /// Stops an entity's looping sound (`S_StopLoopingSound`).
    ///
    /// - Parameter entity: The entity.
    public func stopLoopingSound(entity: Int32) { director.stopLoopingSound(entity: entity) }

    /// Places the listener and works out each channel's volumes (`S_Respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The entity the listener is.
    ///   - origin: Where the listener's head is.
    ///   - axis: Which way the listener faces.
    ///   - isUnderwater: Whether the listener is under water, which 1.32b ignored.
    public func respatialize(entity: Int32, origin: Vector3, axis: Axis, isUnderwater: Bool) {
        director.respatialize(entity: entity, head: origin, axis: axis, milliseconds: milliseconds())
    }

    /// Records where an entity is, for its sounds (`S_UpdateEntityPosition`).
    ///
    /// An entity out of range is kept for ``takeError()``.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Where it is.
    public func updateEntityPosition(entity: Int32, origin: Vector3) {
        do { try director.updateEntityPosition(entity, origin: origin) } catch { self.error = error }
    }

    /// Tops the music up, moves the mixer clock on, frees finished channels and hands the output the frame
    /// (`S_Update`).
    ///
    /// The music is read before the clock moves, as in id, so it is topped up from the last update's sound time.
    public func update() {
        readControls()
        if director.isStarted, !director.isMuted {
            music.update(raw: &raw, soundTime: director.clock.soundTime, musicVolume: musicVolume, read: read)
        }
        let position = MixerClock.position(afterMilliseconds: milliseconds() &- startTime)
        director.update(dmaPosition: position, registry: registry)
        frame &+= 1
        var frame = director.makeFrame()
        frame.rawChunks = raw.takeChunks()
        frame.musicVolume = music.volume
        frame.isMusicStopped = isMusicStopped
        frame.worldChange = worldChange
        worldChange = nil
        frame.settings = AudioSettings(
            volume: volume, isSilenced: !isActive, isOcclusionEnabled: isOcclusionEnabled, reverbLevel: reverbLevel,
            reverbPreset: reverbPreset)
        isMusicStopped = false
        output?.play(frame)
    }

    /// Stops the music and every sound, and mutes until the next registration (`S_DisableSounds`).
    public func disable() {
        stopAllSounds()
        director.disable()
    }

    /// Stops every sound and loop and drops the streamed samples (`S_ClearSoundBuffer`).
    public func clearBuffer() {
        guard director.isStarted else { return }
        raw.reset()
        director.stopAllSounds()
    }
}
