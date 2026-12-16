// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c`: the music and streamed samples of the
// client's sound system (`S_StartBackgroundTrack`, `S_StopBackgroundTrack`, `S_RawSamples`).
extension DirectedSoundSystem {
    /// Starts an introduction, then a loop (`S_StartBackgroundTrack`).
    ///
    /// - Parameters:
    ///   - introduction: The file played once first, `.wav` added if it has no extension.
    ///   - loop: The file played over and over after it, or empty to repeat the introduction.
    public func startBackgroundTrack(introduction: String, loop: String) {
        music.start(introduction: introduction, loop: loop, read: read)
    }

    /// Stops the music and drops its queued samples (`S_StopBackgroundTrack`).
    public func stopBackgroundTrack() {
        if music.playing != nil { isMusicStopped = true }
        music.stop(raw: &raw)
    }

    /// Adds samples the client made, such as a cinematic's, to the streamed samples (`S_RawSamples`).
    ///
    /// Nothing is added while the sound system is stopped or muted.
    ///
    /// - Parameters:
    ///   - count: The number of samples, at `rate`.
    ///   - rate: The samples of each channel in a second.
    ///   - width: The bytes of each sample of one channel: 1 or 2.
    ///   - channels: 1 or 2.
    ///   - data: The samples, interleaved.
    ///   - volume: Their volume, 1 for as they are.
    public func playRawSamples(
        count: Int32, rate: Int32, width: Int32, channels: Int32, data: [UInt8], volume: Float
    ) {
        guard director.isStarted, !director.isMuted else { return }
        raw.add(
            count: count, rate: rate, width: width, channels: channels, data: data, volume: volume,
            stream: .cinematic, soundTime: director.clock.soundTime)
    }

    /// Makes a film's next samples start at the mixer's present time (`s_rawend = s_soundtime`, `cl_cin.c`).
    public func restartRawSamples() { raw.restart(at: director.clock.soundTime) }
}
