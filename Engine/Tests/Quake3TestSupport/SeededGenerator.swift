// SPDX-License-Identifier: GPL-2.0-or-later

/// A random number generator that gives the same numbers on every run, so that a failure can be repeated.
///
/// ```swift
/// var generator = SeededGenerator(seed: 1)
/// let byte = UInt8.random(in: 0...255, using: &generator)
/// ```
public struct SeededGenerator: RandomNumberGenerator {
    /// The last number's source.
    private var state: UInt64

    /// Creates a generator.
    ///
    /// - Parameter seed: What tells one series of numbers from another.
    public init(seed: UInt64) {
        state = seed
    }

    /// Returns the next number (SplitMix64).
    ///
    /// - Returns: The number.
    public mutating func next() -> UInt64 {
        // The generator is defined with arithmetic that wraps.
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
