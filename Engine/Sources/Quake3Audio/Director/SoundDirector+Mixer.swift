// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` and `code/macosx/macosx_snddma.m`.

/// id's mixer clock: where the sound card is and how far the mixer has painted, in stereo sample pairs at
/// 22,050 Hz (`S_GetSoundtime`).
///
/// The Mac's sound card took the mixer's buffer in chunks of 8,192 samples (4,096 pairs), and its position moved only
/// when a chunk was done, so channels start and finish on those steps. The director is given the position; the
/// output works it out from the time it has played.
public struct MixerClock: Equatable, Sendable {
    /// The samples in the sound card's buffer, both channels counted (`s_buffersize`, `dma.samples`).
    public static let bufferSamples: Int32 = 65_536

    /// The samples the card takes at a time, both channels counted (`s_chunksize`, `dma.submission_chunk`).
    public static let submissionChunk: Int32 = 8_192

    /// The output's channels (`dma.channels`).
    public static let channels: Int32 = 2

    /// Returns where the Mac's sound card is after playing for a time: the whole chunks it has played at 22,050
    /// stereo pairs a second, counted in samples of both channels (`SNDDMA_GetDMAPos`, `macosx_snddma.m`).
    ///
    /// ```swift
    /// MixerClock.position(afterMilliseconds: 250)  // 8,192: one chunk of the 11,025 samples played
    /// ```
    ///
    /// - Parameter milliseconds: How long the card has played.
    /// - Returns: The card's position in samples, which never wraps.
    public static func position(afterMilliseconds milliseconds: Int32) -> Int32 {
        let played = Int64(milliseconds) * 441 / 10
        return Int32(truncatingIfNeeded: played / Int64(submissionChunk) * Int64(submissionChunk))
    }

    /// The pair the card has reached (`s_soundtime`).
    public internal(set) var soundTime: Int32 = 0

    /// The pair the mixer paints to, which channels start at and are timed against (`s_paintedtime`).
    public internal(set) var paintedTime: Int32 = 0

    /// The times the card's buffer has wrapped (`buffers`).
    var wraps: Int32 = 0

    /// The card's position at the last update (`oldsamplepos`).
    var lastPosition: Int32 = 0

    /// The sound time of the last mix, so a mix runs only when the card has moved (`ot`).
    var lastMixed: Int32 = -1

    /// Moves the clock to the card's position and returns whether it moved since the last mix (`S_GetSoundtime`).
    ///
    /// - Parameter position: The card's position in samples, both channels counted (`SNDDMA_GetDMAPos`).
    /// - Returns: `true` if the mixer runs this update; otherwise, `false`.
    mutating func advance(to position: Int32) -> Bool {
        let fullSamples = Self.bufferSamples / Self.channels
        if position < lastPosition { wraps &+= 1 }
        lastPosition = position
        soundTime = wraps &* fullSamples &+ position / Self.channels
        // The Mac's chunks are 256 samples or more, so the mixer paints one chunk ahead.
        paintedTime = soundTime &+ Self.submissionChunk
        guard soundTime != lastMixed else { return false }
        lastMixed = soundTime
        return true
    }
}

extension SoundDirector {
    /// Runs the mixer's bookkeeping for the card's position: new channels get their start sample, and channels
    /// mixed to the end are freed (`S_Update`, `S_Update_`, `S_ScanChannelStarts`).
    ///
    /// - Parameters:
    ///   - position: The sound card's position in samples, both channels counted (`SNDDMA_GetDMAPos`).
    ///   - registry: The sounds, for their lengths.
    public mutating func update(dmaPosition position: Int32, registry: SoundRegistry) {
        guard isStarted, !isMuted else { return }
        guard clock.advance(to: position) else { return }
        for index in channels.indices {
            guard let sound = channels[index].sound else { continue }
            if channels[index].startSample == Self.startImmediately {
                channels[index].startSample = clock.paintedTime
                continue
            }
            if channels[index].startSample &+ Int32(registry[sound].mixerLength) <= clock.paintedTime {
                freeChannel(index)
                commands.append(.release(channel: index))
            }
        }
    }

    /// Stops every sound and loop, and frees every channel (`S_StopAllSounds`, `S_ClearSoundBuffer`).
    public mutating func stopAllSounds() {
        guard isStarted else { return }
        loops = [LoopingSound](repeating: LoopingSound(), count: Self.entityCount)
        loopChannels = [SoundChannel](repeating: SoundChannel(), count: Self.channelCount)
        loopChannelCount = 0
        clearChannels()
        commands.append(.stopAll)
    }

    /// Empties every playing channel and puts them all on the free list, the last channel first to be taken
    /// (`S_ChannelSetup`).
    mutating func clearChannels() {
        channels = [SoundChannel](repeating: SoundChannel(), count: Self.channelCount)
        freeChannels = Array(0..<Self.channelCount)
    }

    /// Frees a channel to be taken next (`S_ChannelFree`).
    ///
    /// id threaded its free list through each free channel's first field, overwriting its allocation time; nothing
    /// reads a free channel's time, so the port keeps the list apart.
    ///
    /// - Parameter index: The channel.
    mutating func freeChannel(_ index: Int) {
        channels[index].sound = nil
        freeChannels.append(index)
    }
}
