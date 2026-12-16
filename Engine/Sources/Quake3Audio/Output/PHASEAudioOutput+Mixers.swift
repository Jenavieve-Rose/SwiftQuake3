// SPDX-License-Identifier: GPL-2.0-or-later
import AVFAudio
import PHASE
import Quake3Foundation

extension PHASEAudioOutput {
    /// The identifier of the mixer that places sounds in the world.
    static let spatialMixerIdentifier = "spatial"

    /// The identifier of the mixer that plays sounds at the listener, unplaced.
    static let localMixerIdentifier = "local"

    /// Returns the envelope of the spatial mixer's distance model: a gain of 1 at every distance.
    ///
    /// The fade with distance is each source's gain instead (``SpatialMode/gain(atDistance:)``), because PHASE's
    /// envelopes take at most 16 segments and can't follow the spatial curve within 0.001 (T12.3).
    ///
    /// - Returns: The flat envelope.
    /// - Throws: `EngineError.fatal` if PHASE refuses it.
    static func flatEnvelope() throws(EngineError) -> PHASEEnvelope {
        let segment = PHASEEnvelopeSegment(endPoint: SIMD2(1, 1), curveType: .linear)
        guard let envelope = PHASEEnvelope(startPoint: SIMD2(0, 1), segments: [segment]) else {
            throw .fatal("PHASEAudioOutput: PHASE refused a flat envelope")
        }
        return envelope
    }

    /// Returns the mixer that places a mode's sounds in the world.
    ///
    /// Spatial mode sends the direct sound, early reflections and late reverb, each send a meta-parameter set from
    /// `s_reverbLevel`; classic mode sends the direct sound only (D-12). Neither fades with distance itself, since each source's gain does that, and neither has
    /// directivity: a Quake sound is heard the same from every side.
    ///
    /// - Parameter mode: The mode.
    /// - Returns: The mixer's definition.
    /// - Throws: `EngineError.fatal` if PHASE refuses the pipeline or the envelope.
    static func spatialMixer(for mode: SpatialMode) throws(EngineError) -> PHASESpatialMixerDefinition {
        let flags: PHASESpatialPipeline.Flags =
            mode == .spatial ? [.directPathTransmission, .earlyReflections, .lateReverb] : [.directPathTransmission]
        guard let pipeline = PHASESpatialPipeline(flags: flags) else {
            throw .fatal("PHASEAudioOutput: PHASE refused the \(mode.rawValue) pipeline")
        }
        let sends = [(PHASESpatialCategory.earlyReflections, earlySendParameter), (.lateReverb, lateSendParameter)]
        for (category, identifier) in sends {
            pipeline.entries[category]?.sendLevelMetaParameterDefinition = PHASENumberMetaParameterDefinition(
                value: 1, minimum: 0, maximum: 1, identifier: identifier)
        }
        let mixer = PHASESpatialMixerDefinition(spatialPipeline: pipeline, identifier: spatialMixerIdentifier)
        mixer.distanceModelParameters = PHASEEnvelopeDistanceModelParameters(envelope: try flatEnvelope())
        return mixer
    }

    /// Returns the mixer that plays mono sounds at the listener, dry and unplaced.
    ///
    /// - Returns: The mixer's definition.
    /// - Throws: `EngineError.fatal` if there is no mono channel layout.
    static func localMixer() throws(EngineError) -> PHASEChannelMixerDefinition {
        guard let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_Mono) else {
            throw .fatal("PHASEAudioOutput: no mono channel layout")
        }
        return PHASEChannelMixerDefinition(channelLayout: layout, identifier: localMixerIdentifier)
    }
}
