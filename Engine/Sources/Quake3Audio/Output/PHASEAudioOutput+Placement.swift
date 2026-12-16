// SPDX-License-Identifier: GPL-2.0-or-later
// What the output placed, read back in Quake's terms for the comparison with ioquake3's OpenAL back end (design doc
// 12.9, T12.9). ioquake3 is the reference for spatial sound only, for comparison; none of its code is used.
import PHASE
import Quake3Foundation
import simd

/// The sound a channel's event plays and whether it plays at the listener.
struct ChannelSound {
    /// The sound.
    let sound: SoundHandle

    /// A Boolean value that indicates whether the sound plays unplaced at the listener, on the local mixer.
    let isLocal: Bool
}

/// A sound the output is playing, as it placed it in the last frame, in the terms ioquake3 gave OpenAL.
///
/// ``PHASEAudioOutput/placedSources()`` makes one for each channel with a playing event and each loop. The test
/// T12.9 compares them, frame by frame, with what ioquake3's OpenAL back end set on its sources: a sound at the
/// listener is OpenAL's relative source at the origin; a placed sound is at its point in the world, with a gain that
/// is OpenAL's base gain times its inverse-distance fade, which PHASE's sources carry whole.
///
/// ```swift
/// for placed in output.placedSources() where !placed.isRelative {
///     print(placed.position, placed.gain)
/// }
/// ```
public struct PlacedSource: Equatable, Sendable {
    /// Who plays a placed sound: one of the director's channels or an entity's loop.
    public enum Owner: Equatable, Sendable {
        /// The director's channel of that number.
        case channel(Int)

        /// The loop of that entity.
        case loop(Int32)
    }

    /// The channel or loop that plays the sound.
    public var owner: Owner

    /// The sound.
    public var sound: SoundHandle

    /// A Boolean value that indicates whether the sound plays at the listener, as OpenAL's relative sources at the
    /// origin did.
    public var isRelative: Bool

    /// Where the sound is, in Quake units; zero for a sound at the listener.
    public var position: Vector3

    /// How fast the sound moves, in units a second: a loop's entity's velocity, zero for every other sound.
    public var velocity: Vector3

    /// The sound's gain as heard: the fade for its distance, the loop's own volume and `s_volume`, 0 to 1.
    public var gain: Double
}

extension PHASEAudioOutput {
    /// Returns every sound the output is playing, as it placed it in the last frame: the channels in number order,
    /// then the loops in entity order.
    ///
    /// Sounds the director has released but which PHASE is still finishing are left out, as are streams.
    ///
    /// - Returns: The placed sounds.
    public func placedSources() -> [PlacedSource] {
        let volume = effects.gain
        var placed: [PlacedSource] = []
        for (channel, event) in events.enumerated() {
            guard event != nil, let voice = channelSounds[channel] else { continue }
            let source = sources[channel]
            placed.append(
                PlacedSource(
                    owner: .channel(channel), sound: voice.sound, isRelative: voice.isLocal,
                    position: voice.isLocal ? .zero : Self.origin(of: source.transform), velocity: .zero,
                    gain: (voice.isLocal ? 1 : source.gain) * volume))
        }
        for (entity, voice) in loopVoices.sorted(by: { $0.key < $1.key }) {
            let loopGain = voice.event.metaParameters[Self.gainParameter]?.value as? Double ?? 1
            placed.append(
                PlacedSource(
                    owner: .loop(entity), sound: voice.sound, isRelative: voice.source == nil,
                    position: voice.source.map { Self.origin(of: $0.transform) } ?? .zero,
                    velocity: voice.source == nil ? .zero : voice.velocity,
                    gain: (voice.source?.gain ?? 1) * loopGain * volume))
        }
        return placed
    }

    /// The listener as the output placed it in the last frame: where its head is and which way it faces and is up,
    /// in Quake's axes.
    public var listenerPlacement: (origin: Vector3, forward: Vector3, up: Vector3) {
        let transform = listener.transform
        return (
            Self.origin(of: transform), -AudioSpace.vector(Self.direction(transform.columns.2)),
            AudioSpace.vector(Self.direction(transform.columns.1))
        )
    }

    /// Returns the Quake origin of a PHASE transform.
    ///
    /// - Parameter transform: A transform ``AudioSpace`` made.
    /// - Returns: Its origin in Quake units.
    static func origin(of transform: simd_float4x4) -> Vector3 {
        AudioSpace.vector(direction(transform.columns.3))
    }

    /// Returns the first three components of a transform's column.
    ///
    /// - Parameter column: The column.
    /// - Returns: Its x, y and z.
    static func direction(_ column: SIMD4<Float>) -> SIMD3<Float> {
        SIMD3(column.x, column.y, column.z)
    }
}
