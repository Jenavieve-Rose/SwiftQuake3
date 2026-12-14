// SPDX-License-Identifier: GPL-2.0-or-later

/// The game's own generator of random numbers (`Q_rand`, `Q_random` and `Q_crandom`, `q_math.c`).
///
/// Client and server run it from the same seed to agree on a shotgun's pattern without sending it, so the
/// sequence is part of the protocol. It is unfit for anything that needs real randomness.
///
/// ```swift
/// var random = QuakeRandom(seed: 1)
/// let spread = random.nextSigned() * 700
/// ```
public struct QuakeRandom: Equatable, Sendable {
    /// The last number generated, which decides the next one.
    public private(set) var seed: Int32

    /// Creates a generator.
    ///
    /// - Parameter seed: The start of the sequence. The same seed always gives the same numbers.
    public init(seed: Int32) {
        self.seed = seed
    }

    /// Returns the next integer (`Q_rand`).
    ///
    /// ```swift
    /// var random = QuakeRandom(seed: 1)
    /// random.next()  // 69070
    /// ```
    ///
    /// - Returns: Any 32-bit integer.
    public mutating func next() -> Int32 {
        seed = 69069 &* seed &+ 1
        return seed
    }

    /// Returns the next number from 0 up to, but not including, 1 (`Q_random`).
    ///
    /// ```swift
    /// let chance = random.nextUnit()
    /// ```
    ///
    /// - Returns: One of 65,536 evenly spaced numbers.
    public mutating func nextUnit() -> Float {
        Float(next() & 0xFFFF) / 65536
    }

    /// Returns the next number from -1 up to, but not including, 1 (`Q_crandom`).
    ///
    /// ```swift
    /// let offset = random.nextSigned() * 16
    /// ```
    ///
    /// - Returns: One of 65,536 evenly spaced numbers.
    public mutating func nextSigned() -> Float {
        2 * (nextUnit() - 0.5)
    }
}
