// SPDX-License-Identifier: GPL-2.0-or-later
import AVFAudio
import Foundation
import PHASE
import Quake3Assets

extension PHASEAudioOutput {
    /// Returns the identifier of a sound's samples in PHASE's asset registry.
    ///
    /// - Parameter sound: The sound.
    /// - Returns: The identifier, such as `sound-12`.
    static func assetIdentifier(for sound: SoundHandle) -> String { "sound-\(sound.rawValue)" }

    /// The identifier of a looping event's meta-parameter for its playback rate.
    static let rateParameter = "rate"

    /// The identifier of a looping event's meta-parameter for its gain.
    static let gainParameter = "gain"

    /// The four events each sound has: at a source or at the listener, once or looping.
    static let eventKinds: [(isLocal: Bool, isLooping: Bool)] = [
        (false, false), (true, false), (false, true), (true, true),
    ]

    /// Returns the identifier of one of a sound's four events.
    ///
    /// - Parameters:
    ///   - sound: The sound.
    ///   - isLocal: Whether the event plays at the listener rather than at a source.
    ///   - isLooping: Whether the event loops, for a looping sound, rather than playing once.
    /// - Returns: The identifier, such as `sound-12-spatial` or `sound-12-local-loop`.
    static func eventIdentifier(for sound: SoundHandle, isLocal: Bool, isLooping: Bool = false) -> String {
        let mixer = isLocal ? localMixerIdentifier : spatialMixerIdentifier
        return "\(assetIdentifier(for: sound))-\(mixer)\(isLooping ? "-loop" : "")"
    }

    /// Returns the definition of one of a sound's events: a sampler of its samples on one of the two mixers.
    ///
    /// A looping event has two meta-parameters, set each frame: its rate, for Doppler, and its gain, for a real
    /// loop's lower volume.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the sound's samples.
    ///   - isLocal: Whether the event plays at the listener.
    ///   - isLooping: Whether it loops.
    /// - Returns: The sampler node, the event's root.
    func sampler(of identifier: String, isLocal: Bool, isLooping: Bool) -> PHASESamplerNodeDefinition {
        let mixer: PHASEMixerDefinition = isLocal ? localMixer : spatialMixer
        let sampler = PHASESamplerNodeDefinition(soundAssetIdentifier: identifier, mixerDefinition: mixer)
        sampler.playbackMode = isLooping ? .looping : .oneShot
        sampler.cullOption = .sleepWakeAtRealtimeOffset
        sampler.group = effects
        if isLooping {
            sampler.rateMetaParameterDefinition = PHASENumberMetaParameterDefinition(
                value: 1, minimum: 0.125, maximum: 8, identifier: Self.rateParameter)
            sampler.gainMetaParameterDefinition = PHASENumberMetaParameterDefinition(
                value: 1, minimum: 0, maximum: 1, identifier: Self.gainParameter)
        }
        return sampler
    }

    /// The magnitude of a 16-bit sample that becomes 1 in PHASE: 32,768.
    static let sampleFullScale: Float = 32_768

    /// Returns a sound's samples as the bytes of 32-bit little-endian floats from -1 to 1, one channel after the
    /// other.
    ///
    /// This is the standard format PHASE's sound assets take, as its push streams do (``streamFormat``). PHASE took
    /// 16-bit integers without scaling them, so every sound played at full scale, a square wave; floats are scaled
    /// here, each sample divided by ``sampleFullScale``. The channels are not interleaved: all of the first channel's frames come
    /// first.
    ///
    /// ```swift
    /// let data = PHASEAudioOutput.bytes(of: sample)  // 4 bytes for each sample
    /// ```
    ///
    /// - Parameter sample: The sound's samples, 16-bit and interleaved.
    /// - Returns: The bytes PHASE is given.
    static func bytes(of sample: SoundSample) -> Data {
        let channels = max(1, sample.channelCount)
        var bytes = Data(capacity: sample.samples.count * 4)
        for channel in 0..<channels {
            for index in stride(from: channel, to: sample.samples.count, by: channels) {
                let bits = (Float(sample.samples[index]) / Self.sampleFullScale).bitPattern
                for shift in stride(from: 0, to: 32, by: 8) { bytes.append(UInt8(truncatingIfNeeded: bits >> shift)) }
            }
        }
        return bytes
    }

    /// Loads sounds into PHASE, each with its four events.
    ///
    /// - Parameter sounds: The sounds, in registration order.
    public func load(_ sounds: [AudioFrame.NewSound]) {
        for sound in sounds { load(sound) }
    }

    /// Registers a sound's samples and its four events with PHASE, replacing what an earlier registration left under
    /// the same number.
    ///
    /// The samples keep their own rate and PHASE resamples them, with no normalisation, so quiet sounds stay quiet
    /// (design doc 6.5). A sound PHASE refuses is left out, and its channels stay silent.
    ///
    /// - Parameter sound: The sound and its samples.
    func load(_ sound: AudioFrame.NewSound) {
        if loadedSounds.contains(sound.handle) { unload(sound.handle) }
        let sample = sound.sample
        guard
            let format = AVAudioFormat(
                standardFormatWithSampleRate: Double(sample.sampleRate),
                channels: AVAudioChannelCount(sample.channelCount))
        else { return }
        let registry = engine.assetRegistry
        let identifier = Self.assetIdentifier(for: sound.handle)
        do {
            _ = try registry.registerSoundAsset(
                data: Self.bytes(of: sample), identifier: identifier, format: format, normalizationMode: .none)
            for kind in Self.eventKinds {
                _ = try registry.registerSoundEventAsset(
                    rootNode: sampler(of: identifier, isLocal: kind.isLocal, isLooping: kind.isLooping),
                    identifier: Self.eventIdentifier(
                        for: sound.handle, isLocal: kind.isLocal, isLooping: kind.isLooping))
            }
            loadedSounds.insert(sound.handle)
        } catch {
            unregister(sound.handle)
        }
    }

    /// Removes a sound's samples and events from PHASE.
    ///
    /// - Parameter sound: The sound.
    func unload(_ sound: SoundHandle) {
        unregister(sound)
        loadedSounds.remove(sound)
    }

    /// Unregisters whatever of a sound's events and samples PHASE holds.
    ///
    /// - Parameter sound: The sound.
    func unregister(_ sound: SoundHandle) {
        let registry = engine.assetRegistry
        for kind in Self.eventKinds {
            let identifier = Self.eventIdentifier(for: sound, isLocal: kind.isLocal, isLooping: kind.isLooping)
            if registry.asset(forIdentifier: identifier) != nil {
                registry.unregisterAsset(identifier: identifier, completion: nil)
            }
        }
        if registry.asset(forIdentifier: Self.assetIdentifier(for: sound)) != nil {
            registry.unregisterAsset(identifier: Self.assetIdentifier(for: sound), completion: nil)
        }
    }

    /// Removes every sound from PHASE.
    func unloadAllSounds() {
        for sound in loadedSounds { unload(sound) }
    }
}
