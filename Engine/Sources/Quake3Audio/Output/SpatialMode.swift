// SPDX-License-Identifier: GPL-2.0-or-later
// The classic falloff is ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c`. The spatial falloff
// follows ioquake3's OpenAL backend, the reference the owner chose for spatial sound (design doc D-12); none of its
// code is used, only its distance constants, each named below.

/// How sounds are placed and how they fade with distance: PHASE's spatial sound or 1.32b's dry stereo
/// (`s_spatialMode`).
///
/// Spatial mode, the default, has PHASE place each sound for the output device, with reverb and occlusion, and fades
/// it as ioquake3's OpenAL backend did. Classic mode keeps id's falloff, a straight line from full volume at 80 units
/// to silence at 1,330, with no reverb and no occlusion (design doc D-12).
///
/// The fade is ``gain(atDistance:)``, which the output gives each sound's source every frame, as id's
/// `S_Respatialize` and ioquake3's `S_AL_ScaleGain` recomputed theirs. A PHASE distance envelope can't carry it: it
/// takes at most 16 segments, and none of its curve shapes follows the inverse of a distance.
///
/// ```swift
/// let mode = SpatialMode(variable: "classic")
/// mode.gain(atDistance: 580)  // 0.6
/// ```
public enum SpatialMode: String, CaseIterable, Sendable {
    /// PHASE's spatial sound with ioquake3's OpenAL falloff, reverb and occlusion.
    case spatial

    /// id's stereo pan and straight-line falloff, with no reverb and no occlusion.
    case classic

    /// The distance at which classic sounds start to fade, in units (`SOUND_FULLVOLUME`, `snd_dma.c`).
    public static let classicFullVolumeDistance = 80.0

    /// How much classic sounds fade for each unit beyond full volume (`SOUND_ATTENUATE`, `snd_dma.c`).
    public static let classicAttenuation = 0.0008

    /// The distance within which spatial sounds play at full volume, in units: ioquake3's `s_alMinDistance`, given to
    /// OpenAL as `AL_REFERENCE_DISTANCE` (D-12).
    public static let openALReferenceDistance = 120.0

    /// How fast spatial sounds fade beyond the reference distance: ioquake3's `s_alRolloff`, OpenAL's
    /// `AL_ROLLOFF_FACTOR` (D-12).
    public static let openALRolloff = 2.0

    /// The distance at which ioquake3 starts to fade spatial sounds out on top of OpenAL's falloff, in units:
    /// `s_alMaxDistance` (D-12).
    public static let openALMaximumDistance = 1024.0

    /// How far beyond the maximum distance spatial sounds take to fade out completely, in units:
    /// ioquake3's `s_alGraceDistance` (D-12).
    public static let openALGraceDistance = 512.0

    /// Creates the mode a value of `s_spatialMode` names, or spatial mode for any other value.
    ///
    /// - Parameter variable: The variable's value: `classic`, or anything else for spatial.
    public init(variable: String) {
        self = variable == Self.classic.rawValue ? .classic : .spatial
    }

    /// Returns the gain of a sound at a distance from the listener, from 1 for full volume to 0 for silence.
    ///
    /// Classic mode is `S_SpatializeOrigin`'s distance part: full volume within 80 units, then 0.0008 less for each
    /// unit. Spatial mode is OpenAL's clamped inverse distance as ioquake3 set it up, `120 / (120 + 2 (d − 120))`
    /// beyond 120 units, multiplied beyond 1,024 units by ioquake3's linear fade to silence at 1,536
    /// (`S_AL_ScaleGain`).
    ///
    /// - Parameter distance: The distance in units.
    /// - Returns: The gain, 0 to 1.
    public func gain(atDistance distance: Double) -> Double {
        switch self {
        case .classic:
            let fade = max(distance - Self.classicFullVolumeDistance, 0) * Self.classicAttenuation
            return max(1 - fade, 0)
        case .spatial:
            let reference = Self.openALReferenceDistance
            let clamped = max(distance, reference)
            let inverse = reference / (reference + Self.openALRolloff * (clamped - reference))
            let beyond = distance - Self.openALMaximumDistance
            guard beyond > 0 else { return inverse }
            return inverse * max(1 - beyond / Self.openALGraceDistance, 0)
        }
    }
}
