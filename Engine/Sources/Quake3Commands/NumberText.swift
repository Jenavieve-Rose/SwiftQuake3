// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Numbers written as the console shows them.
extension Float {
    /// The number as C's `%i` writes it when it is whole, and as `%f` does otherwise (`Cvar_SetValue`, `cvar.c`).
    ///
    /// Whole means equal to a 32-bit integer. `%f` gives six digits after the point, rounded to the nearest,
    /// with halves to even.
    ///
    /// - Complexity: O(*n*), where *n* is the number of digits.
    public var consoleText: String {
        let whole = Int32(truncatingLikeX86: Double(self))
        if self == Float(whole) { return String(whole) }
        if isNaN { return "nan" }
        let sign = self.sign == .minus ? "-" : ""
        if isInfinite { return sign + "inf" }
        // From here up a float has no fraction, and it may be too large for the scaling below.
        if magnitude >= 0x1p24 { return "\(sign)\(UInt128(magnitude)).000000" }
        // 24 bits times a million fit a Double's 53, so the product is exact and rounding happens once.
        let millionths = UInt64((Double(magnitude) * 1_000_000).rounded(.toNearestOrEven))
        let digits = String(millionths % 1_000_000)
        let padding = String(repeating: "0", count: 6 - digits.count)
        return "\(sign)\(millionths / 1_000_000).\(padding)\(digits)"
    }
}
