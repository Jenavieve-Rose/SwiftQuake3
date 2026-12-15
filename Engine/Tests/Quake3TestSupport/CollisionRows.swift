// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Collision
public import Quake3Foundation

extension TraceResult {
    /// The result as a row of a capture (`WriteTrace`, `Reference/id/collision.c`).
    public var captureRow: [String] {
        [
            "trace", (startsInSolid ? "1" : "0") + (isAllSolid ? "1" : "0"), fraction.bits, endPosition.bits,
            (plane?.normal ?? .zero).bits + (plane?.distance ?? 0).bits, surfaceFlags.digits, contents.digits,
        ]
    }
}

extension Float {
    /// The number's bits as eight hexadecimal digits.
    public var bits: String { bitPattern.eightHexadecimalDigits }
}

extension Vector3 {
    /// The bits of the three components, one after the other.
    public var bits: String { x.bits + y.bits + z.bits }
}

extension ContentFlags {
    /// The flags as a hexadecimal number.
    public var digits: String { String(rawValue, radix: 16) }
}

extension SurfaceFlags {
    /// The flags as a hexadecimal number.
    public var digits: String { String(rawValue, radix: 16) }
}
