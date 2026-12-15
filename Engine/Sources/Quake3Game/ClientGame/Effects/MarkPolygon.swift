// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// A mark left on the world, such as a bullet hole or a scorch (`markPoly_t`, `cg_local.h`).
///
/// ``NativeClientGame/impactMark(shader:origin:direction:orientation:colour:isAlphaFade:radius:isTemporary:)``
/// makes one for each piece of surface a mark covers; ``NativeClientGame/addMarks()`` draws them and fades
/// them out over their last second.
///
/// ```swift
/// marks.insert(MarkPolygon(time: view.time, shader: shader, isAlphaFade: true, colour: colour,
///                          vertices: vertices), at: 0)
/// ```
struct MarkPolygon: Sendable {
    /// When the mark was made, in client milliseconds.
    var time: Int32

    /// The mark's shader.
    var shader: Int32

    /// A Boolean value that indicates whether the mark fades by its alpha rather than its colour.
    var isAlphaFade: Bool

    /// The mark's red, green, blue and alpha, each from 0 to 1.
    var colour: SIMD4<Float>

    /// The mark's corners, at most 10.
    var vertices: [PolygonVertex]
}

/// A particle of the particle system of `cgame` (`cparticle_t`, `cg_marks.c`).
///
/// baseq3 makes only animated explosion particles, from rockets when `cg_oldRocket` is 0, through
/// ``NativeClientGame/particleExplosion(_:origin:velocity:duration:startSize:endSize:)``.
///
/// ```swift
/// try particleExplosion("explode1", origin: origin, velocity: velocity, duration: 1400, startSize: 20,
///                       endSize: 30)
/// ```
struct Particle: Sendable {
    /// When the particle was made, in client milliseconds.
    var time: Float

    /// When it goes away, in client milliseconds.
    var endTime: Float

    /// Where it starts.
    var origin: Vector3

    /// How it moves, in units a second.
    var velocity: Vector3

    /// Its alpha at its start.
    var alpha: Float

    /// The change of its alpha each second.
    var alphaVelocity: Float

    /// The animation it plays, an index into ``NativeClientGame/particleAnimations``.
    var animation: Int

    /// The frame shown last, or 0 before the first.
    var shader: Int32

    /// Its half width at its start.
    var width: Float

    /// Its half height at its start.
    var height: Float

    /// Its half width at its end.
    var endWidth: Float

    /// Its half height at its end.
    var endHeight: Float

    /// Its turn about the view's direction in degrees, or 0 to face the view upright.
    var roll: Int32
}
