// SPDX-License-Identifier: GPL-2.0-or-later

/// The bytecode's own random numbers, which the retail game module seeds once a level (`srand` and `rand`,
/// `bg_lib.c`, and `random` and `crandom`, `q_shared.h`).
///
/// Each draw steps a 32-bit linear congruential generator and keeps its low 15 bits. The server gives the seed
/// to ``GameModule/initialise(levelTime:randomSeed:isRestart:)``; a native module that drew any other way would
/// make different choices from the bytecode.
///
/// ```swift
/// var random = GameRandom(seed: 1234)
/// let index = random.next() % 4
/// let spread = random.signedFraction() * 16
/// ```
public struct GameRandom: Equatable, Sendable {
    /// The generator's state (`randSeed`).
    public private(set) var seed: UInt32

    /// The largest number ``next()`` returns, 32,767.
    public static let maximum: Int32 = 0x7fff

    /// Creates a generator (`srand`).
    ///
    /// - Parameter seed: The seed; its bits are kept whatever its sign.
    public init(seed: Int32) { self.seed = UInt32(bitPattern: seed) }

    /// Returns the next number, from 0 to 32,767 (`rand`).
    ///
    /// - Returns: The number.
    public mutating func next() -> Int32 {
        seed = 69069 &* seed &+ 1
        return Int32(seed & 0x7fff)
    }

    /// Returns the next number as a fraction from 0 to 1, both included (`random()`).
    ///
    /// - Returns: The fraction, worked out in single precision.
    public mutating func fraction() -> Float { Float(next() & 0x7fff) / Float(Self.maximum) }

    /// Returns the next number as a fraction from −1 to 1 (`crandom()`).
    ///
    /// - Returns: Twice the fraction less one half, in single precision.
    public mutating func signedFraction() -> Float { 2 * (fraction() - 0.5) }
}
