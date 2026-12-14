// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A value that changes over time (`waveForm_t`, `tr_local.h`).
///
/// Colours, texture movements and deforms use them. A script with words missing leaves the rest at 0.
///
/// ```swift
/// let value = wave.base + table[wave.phase + seconds * wave.frequency] * wave.amplitude
/// ```
public struct MaterialWave: Equatable, Sendable {
    /// The shape of a wave (`genFunc_t`).
    ///
    /// ``MaterialWave/function`` holds a wave's.
    public enum Function: Equatable, Sendable {
        /// A sine.
        case sine

        /// One half of the time at 1, the other at −1.
        case square

        /// Up and down in straight lines.
        case triangle

        /// Up in a straight line, then back at once.
        case sawtooth

        /// Down in a straight line, then back at once.
        case inverseSawtooth

        /// A random value that changes smoothly.
        case noise
    }

    /// The shape, or `nil` when the script doesn't say.
    public internal(set) var function: Function?

    /// The value in the middle.
    public internal(set) var base: Float = 0

    /// How far the value goes from the middle.
    public internal(set) var amplitude: Float = 0

    /// The part of a cycle that the wave starts at, 0 to 1.
    public internal(set) var phase: Float = 0

    /// The number of cycles in a second.
    public internal(set) var frequency: Float = 0
}

/// A change to a surface's shape (`deformStage_t`, `tr_local.h`).
///
/// ``MaterialDefinition/deforms`` lists a material's.
///
/// ```swift
/// if case .wave(let spread, let wave) = deform { push(along: normals, by: wave, spread: spread) }
/// ```
public enum MaterialDeform: Equatable, Sendable {
    /// Nothing. A directive with an error in it still takes a place.
    case none

    /// The surface flaps. The spread is how much later the wave is for each unit of position.
    case wave(spread: Float, MaterialWave)

    /// The directions the surface faces sway, which shows in how it is lit.
    case normals(amplitude: Float, frequency: Float)

    /// A bulge runs along the surface.
    case bulge(width: Float, height: Float, speed: Float)

    /// The whole surface moves along a vector and back.
    case move(Vector3, MaterialWave)

    /// The surface is flattened onto the ground as a shadow.
    case projectionShadow

    /// Each square turns to face the player.
    case autosprite

    /// Each rectangle turns to the player round its long side.
    case autosprite2

    /// The surface becomes a line of text, one of the game's eight.
    case text(Int)
}

/// A movement of the image on a surface (`texModInfo_t`, `tr_local.h`).
///
/// ``MaterialStage/textureModifiers`` lists a stage's.
///
/// ```swift
/// if case .scroll(let speed) = modifier { offset += speed * seconds }
/// ```
public enum TextureModifier: Equatable, Sendable {
    /// Nothing, and those after it don't apply either. A directive with an error in it still takes a place.
    case none

    /// The image wobbles like a thing under water. The wave has no function.
    case turbulence(MaterialWave)

    /// The image is repeated this many times each way.
    case scale(SIMD2<Float>)

    /// The image moves at this speed, in images a second.
    case scroll(SIMD2<Float>)

    /// The image grows and shrinks round its centre.
    case stretch(MaterialWave)

    /// The position is multiplied by a matrix, given by its two rows, and then moved.
    case transform(row0: SIMD2<Float>, row1: SIMD2<Float>, translation: SIMD2<Float>)

    /// The image turns at this speed, in degrees a second.
    case rotate(Float)

    /// The entity says how far the image is moved.
    case entityTranslate
}
