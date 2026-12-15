// SPDX-License-Identifier: GPL-2.0-or-later

/// The handles of everything the native `cgame` module loads for itself (`cgMedia_t`, `cg_local.h`).
///
/// ``NativeClientGame`` keeps one in its level state and fills it at `CG_Init`. The shaders, models and sounds
/// are kept apart only to keep each list readable; together they are id's single structure.
///
/// ```swift
/// services.drawStretchPicture(x: 0, y: 0, width: 640, height: 480, textureCoordinates: [0, 0, 1, 1],
///     shader: media.shaders.whiteShader)
/// ```
struct ClientGameMedia: Sendable {
    /// The shaders.
    var shaders = MediaShaders()

    /// The models and skins.
    var models = MediaModels()

    /// The sounds.
    var sounds = MediaSounds()
}

/// A kind of footstep, which picks the sound a player's steps make (`footstep_t`, `cg_local.h`).
///
/// A player's model names its kind in its `animation.cfg`; metal floors and water override it.
///
/// ```swift
/// let step = media.sounds.footsteps[Footstep.metal.rawValue][random & 3]
/// ```
enum Footstep: Int, CaseIterable, Sendable {
    /// Bare feet on an ordinary floor.
    case normal

    /// Boots.
    case boot

    /// Soft, fleshy feet.
    case flesh

    /// Mechanical feet.
    case mechanical

    /// Energy feet.
    case energy

    /// Any feet on metal.
    case metal

    /// Any feet in shallow water.
    case splash
}

/// The channel of an entity's sound, which a later sound on the same channel cuts off (`soundChannel_t`,
/// `q_shared.h`).
///
/// ```swift
/// services.startSound(sound, at: nil, entity: number, channel: SoundChannel.voice.rawValue)
/// ```
enum SoundChannel: Int32, Sendable {
    /// Any free channel; never cut off.
    case automatic

    /// The listener's own sounds, such as menu sounds.
    case local

    /// The weapon's sounds.
    case weapon

    /// The voice: pain, death and taunts.
    case voice

    /// Item pickups.
    case item

    /// The body: footsteps, falls and gibs.
    case body

    /// The listener's messages, such as chat.
    case localSound

    /// The announcer's voice.
    case announcer
}
