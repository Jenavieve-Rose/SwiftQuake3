// SPDX-License-Identifier: GPL-2.0-or-later
// PHASE takes the place of id Software's mixer (`code/client/snd_mix.c`) and DMA back ends (`macosx_snddma.m`).
import Foundation
import PHASE
import Quake3Foundation
import simd

/// The director's frames played on PHASE: the only type that touches PHASE (audit A12.1).
///
/// The output runs a PHASE engine in manual update mode, moved on once a frame by ``play(_:)``. It holds a listener
/// and one source for each of the director's channels, and two mixers: a spatial one that places a channel's sound at
/// its source, and a mono channel mixer for sounds at the listener. Each frame places every source and sets its gain
/// to the mode's fade for its distance from the listener (``SpatialMode``). Each sound becomes a PHASE sound asset and two sound events, one for each mixer, when it first appears
/// in a frame.
///
/// The music and the client's streamed samples play on two push streams, dry and unplaced, each in its own group.
///
/// Each entity's looping sound is a looping event on a source of its own, started and stopped as the loops declared
/// in the frames change (``LoopChange``).
///
/// A channel's sound is an event. Starting a sound starts an event; replacing one stops the old event, as id
/// overwrote the channel; stopping everything stops every event, as id cleared its buffer. A channel the director
/// releases has had all its samples mixed already, up to 8,192 samples before they are heard, so its event is left
/// to finish on its own.
///
/// ```swift
/// let output = try PHASEAudioOutput(mode: .spatial)
/// output.play(frame)
/// output.shutdown()
/// ```
public final class PHASEAudioOutput: AudioOutput {
    /// The engine, updated by hand once a frame.
    let engine: PHASEEngine

    /// The player's ears.
    let listener: PHASEListener

    /// One source for each of the director's channels, by channel number.
    let sources: [PHASESource]

    /// The group every sound effect plays in, whose gain is `s_volume`.
    let effects: PHASEGroup

    /// The group the music plays in, whose gain is id's smoothed music volume.
    let musicGroup: PHASEGroup

    /// The group the client's streamed samples play in, at full gain: id mixed them without `s_volume`.
    let cinematicGroup: PHASEGroup

    /// How sounds are placed and how they fade.
    let mode: SpatialMode

    /// The mixer that places sounds at their sources.
    let spatialMixer: PHASESpatialMixerDefinition

    /// The mixer for sounds at the listener.
    let localMixer: PHASEChannelMixerDefinition

    /// The sounds whose assets are registered.
    var loadedSounds: Set<SoundHandle> = []

    /// The event playing on each channel, by channel number.
    var events: [PHASESoundEvent?]

    /// The sound each channel's event plays and whether it plays at the listener, by channel number; meaningful
    /// only where ``events`` holds an event.
    var channelSounds: [ChannelSound?]

    /// Events of released channels, left to play out; stopped only when everything stops.
    var finishingEvents: [PHASESoundEvent] = []

    /// Each entity's playing loop, by entity number.
    var loopVoices: [Int32: LoopVoice] = [:]

    /// The streams playing.
    var streamVoices: [RawStream: StreamVoice] = [:]

    /// The world's walls, while a map is loaded.
    var worldOccluder: PHASEOccluder?

    /// A Boolean value that indicates whether ``worldOccluder`` is attached to the engine.
    var isOccluderAttached = false

    /// The send to the reverb that every placed sound has, 0 to 1.
    var reverbSend = 1.0

    /// When the output last tried to start a stopped engine.
    var lastRestartAttempt = Date.distantPast

    /// The shortest time between two updates of the engine in ``play(_:)``; zero updates it on every frame.
    ///
    /// PHASE's update recomputes every submix, so updating on every client frame spends about half a core at a few
    /// hundred frames a second. Changes made between updates wait for the next one (owner's call, 18 Dec 2026).
    let updateInterval: Duration

    /// When ``play(_:)`` last updated the engine, or `nil` before the first time.
    var lastUpdate: ContinuousClock.Instant?

    /// The interval the app uses: at most 250 updates a second, so a sound starts at most 4 ms later.
    public static let cappedUpdateInterval = Duration.milliseconds(4)

    /// The number of times the output started a stopped engine again.
    public internal(set) var restartCount = 0

    /// Creates an output and starts its engine.
    ///
    /// - Parameters:
    ///   - mode: How sounds are placed and how they fade.
    ///   - updateInterval: The shortest time between two updates of the engine in ``play(_:)``; zero, the default,
    ///     updates it on every frame. The app passes ``cappedUpdateInterval``.
    /// - Throws: `EngineError.fatal` when PHASE can't start, so the caller can carry on without sound as id did.
    public init(mode: SpatialMode = .spatial, updateInterval: Duration = .zero) throws(EngineError) {
        self.mode = mode
        self.updateInterval = updateInterval
        let engine = PHASEEngine(updateMode: .manual)
        engine.unitsPerMeter = AudioSpace.unitsPerMeter
        engine.defaultReverbPreset = mode == .spatial ? .mediumRoom : .none
        // Classic mode pans by speaker, as near as PHASE comes to 1.32b's left and right volumes.
        engine.outputSpatializationMode = mode == .spatial ? .automatic : .alwaysUseChannelBased
        self.engine = engine
        listener = PHASEListener(engine: engine)
        sources = (0..<SoundDirector.channelCount).map { _ in PHASESource(engine: engine) }
        effects = PHASEGroup(identifier: "effects")
        musicGroup = PHASEGroup(identifier: "music")
        cinematicGroup = PHASEGroup(identifier: "cinematic")
        spatialMixer = try Self.spatialMixer(for: mode)
        localMixer = try Self.localMixer()
        events = Array(repeating: nil, count: SoundDirector.channelCount)
        channelSounds = Array(repeating: nil, count: SoundDirector.channelCount)
        for group in [effects, musicGroup, cinematicGroup] { group.register(engine: engine) }
        try registerStreams()
        do {
            try engine.rootObject.addChild(listener)
            for source in sources { try engine.rootObject.addChild(source) }
            try engine.start()
        } catch {
            throw .fatal("PHASEAudioOutput: PHASE did not start: \(error.localizedDescription)")
        }
    }

    /// Loads the frame's new sounds, carries out its commands, places the listener and each channel's source, and
    /// moves the engine on.
    ///
    /// The engine is updated only when ``updateInterval`` has passed since the last update; until then the frame's
    /// changes wait in PHASE's objects for the next frame that updates it.
    ///
    /// - Parameter frame: The director's frame.
    public func play(_ frame: AudioFrame) {
        apply(frame.settings)
        for command in frame.commands { perform(command) }
        listener.transform = AudioSpace.transform(origin: frame.listenerOrigin, axis: frame.listenerAxis)
        for (channel, origin) in frame.channelOrigins.enumerated() {
            guard let origin else { continue }
            sources[channel].transform = AudioSpace.transform(origin: origin)
            sources[channel].gain = mode.gain(atDistance: Double(simd_distance(origin, frame.listenerOrigin)))
        }
        playWorld(frame)
        playLoops(frame)
        playStreams(frame)
        finishingEvents.removeAll { event in event.renderingState == .stopped }
        let now = ContinuousClock.now
        if let lastUpdate, now - lastUpdate < updateInterval { return }
        lastUpdate = now
        engine.update()
    }

    /// Carries out one of the director's commands.
    ///
    /// - Parameter command: The command.
    func perform(_ command: AudioCommand) {
        switch command {
        case .start(let channel, let sound, let placement):
            start(sound, on: channel, at: placement)
        case .replace(let channel, let sound, let placement):
            events[channel]?.stopAndInvalidate()
            events[channel] = nil
            start(sound, on: channel, at: placement)
        case .release(let channel):
            if let event = events[channel] { finishingEvents.append(event) }
            events[channel] = nil
        case .stopAll:
            stopAllEvents()
        }
    }

    /// Starts a sound's event on a channel: on the channel's source for a placed sound, on the local mixer for one at
    /// the listener.
    ///
    /// A sound that failed to load, or an event PHASE refuses, is skipped: the channel stays silent, as a sound with
    /// no samples would be.
    ///
    /// - Parameters:
    ///   - sound: The sound.
    ///   - channel: The director's channel.
    ///   - placement: Where the sound plays.
    func start(_ sound: SoundHandle, on channel: Int, at placement: SoundPlacement) {
        if let old = events[channel] { finishingEvents.append(old) }
        events[channel] = nil
        guard loadedSounds.contains(sound) else { return }
        let parameters = PHASEMixerParameters()
        let isLocal = Self.isLocal(placement, mode: mode)
        switch placement {
        case .fixed(let origin), .listenerFixed(let origin):
            sources[channel].transform = AudioSpace.transform(origin: origin)
        case .listener, .entity: break
        }
        if !isLocal {
            parameters.addSpatialMixerParameters(
                identifier: Self.spatialMixerIdentifier, source: sources[channel], listener: listener)
        }
        let identifier = Self.eventIdentifier(for: sound, isLocal: isLocal)
        guard let event = try? PHASESoundEvent(engine: engine, assetIdentifier: identifier, mixerParameters: parameters)
        else { return }
        setReverbSend(of: event)
        event.start(completion: nil)
        events[channel] = event
        channelSounds[channel] = ChannelSound(sound: sound, isLocal: isLocal)
    }

    /// Returns `true` if a sound with a placement plays unplaced at the listener in a mode; otherwise, `false`.
    ///
    /// A sound that follows the listener's entity always does. One the listener's entity makes at a fixed point does
    /// only in classic mode, as in id's mixer; spatial mode places it, as ioquake3 did.
    ///
    /// - Parameters:
    ///   - placement: The director's placement.
    ///   - mode: The output's mode.
    /// - Returns: Whether the sound goes to the local mixer.
    static func isLocal(_ placement: SoundPlacement, mode: SpatialMode) -> Bool {
        switch placement {
        case .listener: true
        case .listenerFixed: mode == .classic
        case .fixed, .entity: false
        }
    }

    /// Returns `true` if a channel's event is playing; otherwise, `false`.
    ///
    /// - Parameter channel: The director's channel.
    /// - Returns: Whether PHASE is rendering the channel's sound.
    public func isPlaying(channel: Int) -> Bool { events[channel]?.renderingState == .started }

    /// Returns the gain the output gave a channel's source for its distance from the listener.
    ///
    /// - Parameter channel: The director's channel.
    /// - Returns: The gain, 0 to 1.
    public func sourceGain(channel: Int) -> Double { sources[channel].gain }

    /// The number of sounds loaded into PHASE.
    public var loadedSoundCount: Int { loadedSounds.count }

    /// Stops every event, playing or finishing.
    func stopAllEvents() {
        for event in events.compactMap(\.self) + finishingEvents { event.stopAndInvalidate() }
        events = Array(repeating: nil, count: SoundDirector.channelCount)
        finishingEvents = []
        stopAllLoops()
        stopStream(.music)
        stopStream(.cinematic)
    }

    /// Stops every sound, releases every asset and stops the engine.
    public func shutdown() {
        stopAllEvents()
        removeWorld()
        engine.update()
        let sounds = Array(loadedSounds)
        unloadAllSounds()
        releaseAssets(of: sounds)
        for group in [effects, musicGroup, cinematicGroup] { group.unregisterFromEngine() }
        engine.rootObject.removeChildren()
        engine.update()
        engine.stop()
    }

    /// Unregisters the sounds' assets and the streams' events, updating the engine until PHASE holds none of them.
    ///
    /// PHASE refuses to unregister an asset while an event that used it is still being torn down, which takes an
    /// update or two of the engine, so the unregistrations are repeated after each update. It gives up after half a
    /// second, so a shutdown never hangs.
    ///
    /// - Parameter sounds: The sounds that were loaded.
    func releaseAssets(of sounds: [SoundHandle]) {
        let registry = engine.assetRegistry
        for _ in 0..<100 {
            let held = heldAssets(for: sounds)
            if held.isEmpty { return }
            for identifier in held { registry.unregisterAsset(identifier: identifier, completion: nil) }
            engine.update()
            Thread.sleep(forTimeInterval: 0.005)
        }
    }
}
