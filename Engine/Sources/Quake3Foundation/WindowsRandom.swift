// SPDX-License-Identifier: GPL-2.0-or-later
//
// Follows: the `rand` and `srand` of the C library that id's Windows build linked

/// The generator of `rand` in the C library of id's Windows build: a linear congruence, 15 bits a number.
///
/// id's engine code calls the C library's `rand`, so its numbers depend on the build. The port follows the
/// Windows build, the one most players ran: the renderer's noise table (`tr_noise.c`) and the bot library's
/// random choices (`random()` in `botlib/*.c`) draw from it. Each user owns its own generator.
///
/// ```swift
/// var random = WindowsRandom(seed: 1001)
/// let first = random.next()
/// let fraction = random.nextFraction()
/// ```
public struct WindowsRandom: Equatable, Sendable {
    /// The largest number ``next()`` returns (`RAND_MAX`).
    public static let maximum: Int32 = 0x7FFF

    /// The generator's state.
    private var state: UInt32

    /// Creates a generator (`srand`).
    ///
    /// - Parameter seed: The seed; a C library that was never seeded starts as if seeded with 1.
    public init(seed: UInt32 = 1) { state = seed }

    /// Returns the next number (`rand`).
    ///
    /// - Returns: A number from 0 to ``maximum``.
    public mutating func next() -> Int32 {
        state = state &* 214_013 &+ 2_531_011
        return Int32((state >> 16) & 0x7FFF)
    }

    /// Returns the next number as a fraction from 0 to 1 (`random()`, `q_shared.h`).
    ///
    /// It is `(rand() & 0x7fff) / ((float)0x7fff)`, in single precision.
    ///
    /// ```swift
    /// var random = WindowsRandom(seed: 1)
    /// random.nextFraction()  // 41 / 32767
    /// ```
    ///
    /// - Returns: A fraction from 0 to 1, both included.
    public mutating func nextFraction() -> Float { Float(next() & 0x7FFF) / Float(0x7FFF) }
}
