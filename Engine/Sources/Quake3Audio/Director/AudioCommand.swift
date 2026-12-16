// SPDX-License-Identifier: GPL-2.0-or-later

public import Quake3Foundation

/// Where a started sound plays from.
public enum SoundPlacement: Equatable, Sendable {
    /// From the listener's own head, at full volume: a local sound, or one of the listener's entity.
    case listener

    /// From an entity, following it as it moves (`fixed_origin` unset).
    case entity(Int32)

    /// From a fixed point in the world (`fixed_origin` set).
    case fixed(Vector3)

    /// From a fixed point, made by the listener's own entity.
    ///
    /// Classic mode plays it at the listener at full volume, as id's `S_Respatialize` plays every sound of the
    /// listener's entity. Spatial mode places it at the point, as ioquake3's OpenAL back end did: only a sound that
    /// follows the listener's entity is heard from the listener's head (design doc D-12).
    case listenerFixed(Vector3)
}

/// An instruction from ``SoundDirector`` to the audio output: what to start, release and stop.
///
/// The director decides every rule of id's mixer, which sound takes which of the 96 channels and when, and the
/// output only carries the decisions out. A channel the director releases has finished in id's mixer, whose
/// painting ran ahead of what the speakers played, so the output lets its sound end by itself; a channel started
/// while its old sound still sounds cuts that sound only when the start replaced it (``replace``).
///
/// ```swift
/// for command in director.takeCommands() {
///     if case .start(let channel, let sound, let placement) = command { output.play(sound, on: channel, at: placement) }
/// }
/// ```
public enum AudioCommand: Equatable, Sendable {
    /// A sound starts on a free channel.
    case start(channel: Int, sound: SoundHandle, placement: SoundPlacement)

    /// A sound starts on a channel taken from a sound still playing, which stops.
    case replace(channel: Int, sound: SoundHandle, placement: SoundPlacement)

    /// A channel's sound has been fully mixed, and the channel is free again (`S_ChannelFree`).
    case release(channel: Int)

    /// Every sound and the music stop (`S_StopAllSounds`).
    case stopAll
}
