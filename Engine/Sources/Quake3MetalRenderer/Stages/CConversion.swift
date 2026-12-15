// SPDX-License-Identifier: GPL-2.0-or-later

/// C's conversions from floating point to integers, as id's code compiled for the reference does them.
///
/// id's portable build defines `myftol(x)` as `(int)(x)`, which truncates towards zero. A value outside `int`'s
/// range has no meaning in C; the reference, built for arm64, saturates, and so does the port, with NaN as 0.
///
/// ```swift
/// CConversion.truncated(-2.7)  // -2
/// ```
enum CConversion {
    /// Returns a number truncated towards zero, saturated to `Int32` (`myftol`, `(int)`).
    ///
    /// - Parameter value: The number.
    /// - Returns: Its whole part, or `Int32.min` or `Int32.max` when it doesn't fit, and 0 for NaN.
    static func truncated(_ value: Float) -> Int32 {
        guard !value.isNaN else { return 0 }
        if value >= 2_147_483_648 { return .max }
        if value <= -2_147_483_648 { return .min }
        return Int32(value.rounded(.towardZero))
    }

    /// Returns a double truncated towards zero, saturated to `Int32`.
    ///
    /// - Parameter value: The number.
    /// - Returns: Its whole part, or `Int32.min` or `Int32.max` when it doesn't fit, and 0 for NaN.
    static func truncated(_ value: Double) -> Int32 {
        guard !value.isNaN else { return 0 }
        if value >= 2_147_483_648 { return .max }
        if value <= -2_147_483_649 { return .min }
        return Int32(value.rounded(.towardZero))
    }

    /// Returns a number converted to a byte as C converts it through `int`: truncated, then its low 8 bits.
    ///
    /// - Parameter value: The number.
    /// - Returns: The byte.
    static func byte(_ value: Float) -> UInt8 { UInt8(truncatingIfNeeded: truncated(value)) }
}
