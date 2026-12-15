// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The effects of a shot hitting a wall, chosen by its weapon in `CG_MissileHitWall`.
///
/// ```swift
/// let impact = WallImpact(sound: sound, mark: media.shaders.holeMarkShader, radius: 12)
/// ```
struct WallImpact: Sendable {
    /// The explosion's model, or 0 for no explosion.
    var model: Int32 = 0

    /// The explosion's shader.
    var shader: Int32 = 0

    /// The sound, or 0 for none.
    var sound: Int32 = 0

    /// The mark's shader.
    var mark: Int32 = 0

    /// The mark's radius.
    var radius: Float = 32

    /// The explosion's light, or 0 for none.
    var light: Float = 0

    /// A Boolean value that indicates whether the explosion is a sprite facing the view.
    var isSprite = false

    /// The explosion's life, in milliseconds.
    var duration: Int32 = 600

    /// The light's colour.
    var lightColour = Vector3(1, 1, 0)
}
