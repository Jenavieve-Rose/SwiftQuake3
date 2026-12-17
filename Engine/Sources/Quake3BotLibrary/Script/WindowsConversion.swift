// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: the conversion of a `double` to `unsigned long` in id's Windows build (Visual C++ 6's `_ftol`)

/// The arithmetic of id's Windows build where it differs from the port's machine.
///
/// The bot library was compiled with Visual C++ 6 for 32-bit Windows, the build most players ran: there a `long` had
/// 32 bits, and a `double` became an integer through `_ftol`, which truncated it to 64 bits and kept the low 32. An
/// arm64 conversion saturates instead, so `-3.8` would give 0 where id's gave `0xFFFFFFFD`.
///
/// ```swift
/// WindowsConversion.unsignedLong(-3.8)  // 0xFFFFFFFD
/// ```
enum WindowsConversion {
    /// Returns a `double` as id's Windows build made it an `unsigned long`.
    ///
    /// A value outside 64-bit integers, or not a number, gives the x87 unit's integer indefinite, whose low 32 bits
    /// are zero.
    ///
    /// - Parameter value: The value.
    /// - Returns: The low 32 bits of the value truncated towards zero.
    static func unsignedLong(_ value: Double) -> UInt32 {
        guard value >= -0x1p63 && value < 0x1p63 else { return 0 }
        return UInt32(truncatingIfNeeded: Int64(value))
    }
}
