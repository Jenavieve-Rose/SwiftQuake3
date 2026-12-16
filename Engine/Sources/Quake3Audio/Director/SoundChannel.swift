// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_local.h`.

public import Quake3Foundation

/// One of the mixer's channels: a sound playing, where it comes from and how loud it is on each side (`channel_t`).
///
/// The director keeps 96 playing channels and 96 loop channels, as id did. A playing channel holds a sound from
/// the moment the game starts it until the mixer has painted its last sample; a loop channel holds one frame's
/// merged looping sound. Volumes run from 0 to 255 after spatialisation, which the classic output pans with.
///
/// ```swift
/// for (number, channel) in director.channels.enumerated() where channel.sound != nil {
///     print(number, channel.entity, channel.leftVolume, channel.rightVolume)
/// }
/// ```
public struct SoundChannel: Equatable, Sendable {
    /// The engine's milliseconds when the channel was taken, which the stealing rules compare (`allocTime`).
    public var allocationTime: Int32 = 0

    /// The mixer sample the sound starts at, or ``SoundDirector/startImmediately`` until the next mix sets it
    /// (`startSample`).
    public var startSample: Int32 = 0

    /// The entity the sound belongs to, so a new sound can replace it (`entnum`).
    public var entity: Int32 = 0

    /// The entity's channel, such as `CHAN_WEAPON`, which only the announcer's protects from stealing
    /// (`entchannel`).
    public var entityChannel: Int32 = 0

    /// The left side's volume after spatialisation, 0 to 255 (`leftvol`).
    public var leftVolume: Int32 = 0

    /// The right side's volume after spatialisation, 0 to 255 (`rightvol`).
    public var rightVolume: Int32 = 0

    /// The volume before spatialisation: 127 for every started sound (`master_vol`).
    public var masterVolume: Int32 = 0

    /// The rate the looping sound plays at for Doppler this frame, 1 for none (`dopplerScale`).
    public var dopplerScale: Float = 0

    /// The Doppler rate of the frame before, which the mixer eased from (`oldDopplerScale`).
    public var oldDopplerScale: Float = 0

    /// Where the sound plays when ``hasFixedOrigin`` is set (`origin`).
    public var origin = Vector3.zero

    /// A Boolean value that indicates whether the sound stays at ``origin`` rather than following its entity
    /// (`fixed_origin`).
    public var hasFixedOrigin = false

    /// The sound playing, or `nil` for a free channel (`thesfx`).
    public var sound: SoundHandle?

    /// A Boolean value that indicates whether the looping sound's rate changes for Doppler (`doppler`).
    public var isDoppler = false
}

/// An entity's looping sound as the game declared it this frame (`loopSound_t`).
///
/// The game adds each entity's loop every frame; an ordinary loop is dropped when the frame's loops are cleared,
/// and a real one (`S_AddRealLoopingSound`) stays until it is stopped. The director merges the loops that share a
/// sound into one loop channel. ``origin`` doubles as the entity's position for sounds that follow it.
public struct LoopingSound: Equatable, Sendable {
    /// Where the entity is, which sounds that follow it play from (`origin`).
    public var origin = Vector3.zero

    /// How fast the entity moves, for Doppler (`velocity`).
    public var velocity = Vector3.zero

    /// The sound looping, or `nil` before one was ever added (`sfx`).
    public var sound: SoundHandle?

    /// The loop pass that merged this loop into an earlier one with the same sound (`mergeFrame`).
    public var mergeFrame: Int32 = 0

    /// A Boolean value that indicates whether the loop plays this frame (`active`).
    public var isActive = false

    /// A Boolean value that indicates whether clearing the frame's loops stops it: set for ordinary loops, clear
    /// for real ones (`kill`).
    public var isKilledByClearing = false

    /// A Boolean value that indicates whether the loop's rate changes for Doppler (`doppler`).
    public var isDoppler = false

    /// The Doppler rate this frame (`dopplerScale`).
    public var dopplerScale: Float = 0

    /// The Doppler rate of the frame before (`oldDopplerScale`).
    public var oldDopplerScale: Float = 0

    /// The client frame the loop was last added in (`framenum`).
    public var frameNumber: Int32 = 0
}
