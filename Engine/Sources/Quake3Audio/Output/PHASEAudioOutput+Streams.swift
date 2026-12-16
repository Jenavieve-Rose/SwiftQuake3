// SPDX-License-Identifier: GPL-2.0-or-later
// PHASE takes the place of id Software's streamed samples in the mixer (`S_PaintChannels`, `snd_mix.c`).
import AVFAudio
import PHASE
import Quake3Foundation

/// A stream of raw samples playing on PHASE: a push-stream event and the samples queued on it.
final class StreamVoice {
    /// The playing event.
    let event: PHASESoundEvent

    /// The event's push stream, which takes the samples.
    let node: PHASEPushStreamNode

    /// The samples queued on the stream since it started, for tests.
    var queuedSamples: Int = 0

    /// Creates a voice for a started event.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - node: Its push stream.
    init(event: PHASESoundEvent, node: PHASEPushStreamNode) {
        self.event = event
        self.node = node
    }
}

extension PHASEAudioOutput {
    /// The identifier of the stereo mixer the streams play on, dry and unplaced.
    static let streamMixerIdentifier = "stream"

    /// The identifier of a stream's push-stream node.
    static let pushStreamIdentifier = "push"

    /// The format of the streams' samples: 22,050 Hz stereo, the mixer's rate, in the deinterleaved 32-bit floats
    /// PHASE's push streams take.
    static let streamFormat = AVAudioFormat(
        standardFormatWithSampleRate: Double(RawSampleBuffer.mixerRate), channels: 2)

    /// Returns the identifier of a stream's event.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: `stream-music` or `stream-cinematic`.
    static func streamEventIdentifier(for stream: RawStream) -> String {
        switch stream {
        case .music: "stream-music"
        case .cinematic: "stream-cinematic"
        }
    }

    /// Registers each stream's event: a push stream on a stereo channel mixer, in the stream's own group.
    ///
    /// - Throws: `EngineError.fatal` when there is no stereo layout or PHASE refuses an event.
    func registerStreams() throws(EngineError) {
        guard let format = Self.streamFormat,
            let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_Stereo)
        else { throw .fatal("PHASEAudioOutput: no stereo stream format") }
        let mixer = PHASEChannelMixerDefinition(channelLayout: layout, identifier: Self.streamMixerIdentifier)
        for (stream, group) in [(RawStream.music, musicGroup), (.cinematic, cinematicGroup)] {
            let node = PHASEPushStreamNodeDefinition(
                mixerDefinition: mixer, format: format, identifier: Self.pushStreamIdentifier)
            node.group = group
            do {
                _ = try engine.assetRegistry.registerSoundEventAsset(
                    rootNode: node, identifier: Self.streamEventIdentifier(for: stream))
            } catch {
                throw .fatal("PHASEAudioOutput: PHASE refused a stream: \(error.localizedDescription)")
            }
        }
    }

    /// Queues the frame's streamed samples, sets the music's gain, and drops queued music that stopped.
    ///
    /// Everything stopping drops both streams, as id's cleared buffer did; that happens in ``perform(_:)``.
    ///
    /// - Parameter frame: The director's frame.
    func playStreams(_ frame: AudioFrame) {
        if frame.isMusicStopped { stopStream(.music) }
        musicGroup.gain = Double(frame.musicVolume)
        for chunk in frame.rawChunks { queue(chunk) }
    }

    /// Queues a chunk on its stream, starting the stream first if it isn't playing.
    ///
    /// The chunks of a stream are queued back to back, so an introduction runs into its loop with no gap. A chunk
    /// that starts later than the last one ended follows a stream that ran dry, whose gap was already heard.
    ///
    /// - Parameter chunk: The samples.
    func queue(_ chunk: RawChunk) {
        guard let voice = streamVoices[chunk.stream] ?? startStream(chunk.stream), let format = Self.streamFormat,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count)),
            let channels = unsafe buffer.floatChannelData
        else { return }
        buffer.frameLength = AVAudioFrameCount(chunk.count)
        // The buffer holds `chunk.count` frames in each of its two channels: the writes stay inside it.
        for index in chunk.left.indices {
            unsafe channels[0][index] = Float(chunk.left[index]) / RawChunk.fullScale
            unsafe channels[1][index] = Float(chunk.right[index]) / RawChunk.fullScale
        }
        voice.node.scheduleBuffer(buffer: buffer)
        voice.queuedSamples += chunk.left.count
    }

    /// Starts a stream's event.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The playing voice, or `nil` if PHASE refuses the event.
    func startStream(_ stream: RawStream) -> StreamVoice? {
        guard
            let event = try? PHASESoundEvent(
                engine: engine, assetIdentifier: Self.streamEventIdentifier(for: stream)),
            let node = event.pushStreamNodes[Self.pushStreamIdentifier]
        else { return nil }
        event.start(completion: nil)
        let voice = StreamVoice(event: event, node: node)
        streamVoices[stream] = voice
        return voice
    }

    /// Stops a stream and drops its queued samples.
    ///
    /// - Parameter stream: The stream.
    func stopStream(_ stream: RawStream) {
        streamVoices.removeValue(forKey: stream)?.event.stopAndInvalidate()
    }

    /// Returns the number of samples queued on a stream since it last started, or `nil` when it isn't playing.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The samples queued.
    public func queuedSamples(on stream: RawStream) -> Int? { streamVoices[stream]?.queuedSamples }

    /// The music's gain.
    public var musicGain: Double { musicGroup.gain }
}
