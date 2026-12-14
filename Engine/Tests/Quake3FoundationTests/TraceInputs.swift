// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport

/// The random inputs of `math.txt`, drawn as `Reference/id/math.c` draws them.
///
/// ```swift
/// var inputs = TraceInputs(random: QuakeRandom(seed: 2))
/// let angles = inputs.angles()
/// ```
struct TraceInputs {
    /// The port's generator, seeded with the section's number.
    var random: QuakeRandom

    /// Draws a coordinate between -4,096 and 4,096.
    ///
    /// - Returns: The coordinate, in world units.
    mutating func coordinate() -> Float { random.nextSigned() * 4096 }

    /// Draws an angle between -720 and 720 degrees.
    ///
    /// - Returns: The angle in degrees.
    mutating func degrees() -> Float { random.nextSigned() * 720 }

    /// Draws a point.
    ///
    /// - Returns: Three coordinates, drawn in x, y, z order.
    mutating func point() -> Vector3 {
        let x = coordinate()
        let y = coordinate()
        return Vector3(x, y, coordinate())
    }

    /// Draws a set of angles.
    ///
    /// - Returns: The angles, drawn in pitch, yaw, roll order.
    mutating func angles() -> Angles {
        let pitch = degrees()
        let yaw = degrees()
        return Angles(pitch: pitch, yaw: yaw, roll: degrees())
    }

    /// Draws a unit vector.
    ///
    /// - Returns: A point, normalized.
    mutating func direction() -> Vector3 { point().normalized }
}

/// A row of `math.txt`: values written as their 32-bit patterns, eight hexadecimal digits each.
///
/// ```swift
/// Row(Float(1), Vector3(0, 0, 2)).text  // "3f800000000000000000000040000000"
/// ```
struct Row {
    /// The digits written so far.
    private(set) var text = ""

    /// Creates a row of the given values.
    ///
    /// - Parameter values: The values to write, in order.
    init(_ values: any RowValue...) {
        for value in values { append(value) }
    }

    /// Appends a value.
    ///
    /// - Parameter value: The value to write.
    mutating func append(_ value: any RowValue) {
        for pattern in value.bitPatterns {
            text += pattern.eightHexadecimalDigits
        }
    }
}

/// A type that can be written to a ``Row``.
protocol RowValue {
    /// The value's 32-bit words, in order.
    var bitPatterns: [UInt32] { get }
}

extension Float: RowValue {
    /// The number's IEEE 754 pattern.
    var bitPatterns: [UInt32] { [bitPattern] }
}

extension Int32: RowValue {
    /// The integer's two's complement pattern.
    var bitPatterns: [UInt32] { [UInt32(bitPattern: self)] }
}

extension Vector3: RowValue {
    /// The patterns of x, y and z.
    var bitPatterns: [UInt32] { [x.bitPattern, y.bitPattern, z.bitPattern] }
}
