// SPDX-License-Identifier: GPL-2.0-or-later
// PHASE takes the place of id Software's loop mixing (`S_AddLoopSounds`, `snd_dma.c`; `S_PaintChannels`,
// `snd_mix.c`).
import Foundation
import PHASE
import Quake3Foundation
import simd

/// An entity's loop playing on PHASE.
struct LoopVoice {
    /// The looping sound.
    let sound: SoundHandle

    /// The loop's own source, or `nil` for a loop at the listener, which plays unplaced.
    let source: PHASESource?

    /// The looping event.
    let event: PHASESoundEvent

    /// The entity's velocity as last placed, in units a second, which gives the loop's Doppler rate.
    var velocity = Vector3.zero
}

extension PHASEAudioOutput {
    /// Starts, moves and stops the frame's loops: the loops newly declared start, those no longer declared stop, and
    /// every playing loop takes its entity's place, distance gain and Doppler rate.
    ///
    /// - Parameter frame: The director's frame.
    func playLoops(_ frame: AudioFrame) {
        let change = LoopChange(from: loopVoices.mapValues(\.sound), to: frame.loops)
        for entity in change.stopped { stopLoop(entity: entity) }
        for loop in change.started { startLoop(loop, listenerEntity: frame.listenerEntity) }
        for loop in change.started + change.continued { place(loop, in: frame) }
    }

    /// Starts an entity's loop on a source of its own, or unplaced when the entity is the listener.
    ///
    /// A sound that never loaded, or an event PHASE refuses, leaves the loop silent until it changes.
    ///
    /// - Parameters:
    ///   - loop: The declared loop.
    ///   - listenerEntity: The entity the listener is.
    func startLoop(_ loop: DeclaredLoop, listenerEntity: Int32) {
        guard loadedSounds.contains(loop.sound) else { return }
        let isLocal = loop.entity == listenerEntity
        let parameters = PHASEMixerParameters()
        var source: PHASESource?
        if !isLocal {
            let placed = PHASESource(engine: engine)
            guard (try? engine.rootObject.addChild(placed)) != nil else { return }
            parameters.addSpatialMixerParameters(
                identifier: Self.spatialMixerIdentifier, source: placed, listener: listener)
            source = placed
        }
        let identifier = Self.eventIdentifier(for: loop.sound, isLocal: isLocal, isLooping: true)
        guard let event = try? PHASESoundEvent(engine: engine, assetIdentifier: identifier, mixerParameters: parameters)
        else {
            if let source { engine.rootObject.removeChild(source) }
            return
        }
        setReverbSend(of: event)
        event.start(completion: nil)
        loopVoices[loop.entity] = LoopVoice(sound: loop.sound, source: source, event: event)
    }

    /// Places a playing loop, and sets its gain and rate for this frame.
    ///
    /// The source's gain is the mode's fade for its distance; the event's gain is the loop's own volume. In spatial
    /// mode the rate is OpenAL's Doppler shift for the entity's speed, as ioquake3 had it; in classic mode it is the
    /// rate id's mixer used.
    ///
    /// - Parameters:
    ///   - loop: The declared loop.
    ///   - frame: The frame, for the listener and `s_doppler`.
    func place(_ loop: DeclaredLoop, in frame: AudioFrame) {
        guard let voice = loopVoices[loop.entity] else { return }
        if let source = voice.source {
            source.transform = AudioSpace.transform(origin: loop.origin)
            source.gain = mode.gain(atDistance: Double(simd_distance(loop.origin, frame.listenerOrigin)))
        }
        loopVoices[loop.entity]?.velocity = loop.velocity
        voice.event.metaParameters[Self.gainParameter]?.value = loop.gain
        voice.event.metaParameters[Self.rateParameter]?.value = rate(of: loop, in: frame)
    }

    /// Returns the rate a loop plays at for Doppler in this output's mode.
    ///
    /// - Parameters:
    ///   - loop: The declared loop.
    ///   - frame: The frame, for the listener and `s_doppler`.
    /// - Returns: The rate, 1 for no shift.
    func rate(of loop: DeclaredLoop, in frame: AudioFrame) -> Double {
        switch mode {
        case .classic: loop.classicRate
        case .spatial:
            frame.isDopplerEnabled
                ? DopplerShift.openALRate(source: loop.origin, velocity: loop.velocity, listener: frame.listenerOrigin)
                : 1
        }
    }

    /// Stops an entity's loop and removes its source.
    ///
    /// - Parameter entity: The entity.
    func stopLoop(entity: Int32) {
        guard let voice = loopVoices.removeValue(forKey: entity) else { return }
        voice.event.stopAndInvalidate()
        if let source = voice.source { engine.rootObject.removeChild(source) }
    }

    /// Stops every loop.
    func stopAllLoops() {
        for entity in Array(loopVoices.keys) { stopLoop(entity: entity) }
    }

    /// Returns the rate and gain an entity's playing loop was given, or `nil` when it has none.
    ///
    /// - Parameter entity: The entity.
    /// - Returns: The loop's sound, its event's rate and gain, and its source's gain (1 for a loop at the listener).
    public func loopState(entity: Int32) -> (sound: SoundHandle, rate: Double, gain: Double, sourceGain: Double)? {
        guard let voice = loopVoices[entity] else { return nil }
        let rate = voice.event.metaParameters[Self.rateParameter]?.value as? Double ?? 1
        let gain = voice.event.metaParameters[Self.gainParameter]?.value as? Double ?? 1
        return (voice.sound, rate, gain, voice.source?.gain ?? 1)
    }
}
