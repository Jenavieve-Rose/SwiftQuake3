// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The game's arithmetic on single angles in degrees (`q_math.c`).
///
/// Several functions round an angle to one of 65,536 steps around the circle, the precision the network
/// protocol sends. Constants are doubles where id's are, since the intermediate precision decides the result's
/// last bit. It has no cases because it is never instantiated.
///
/// ```swift
/// QuakeAngle.delta(10, 350)  // about 20
/// ```
public enum QuakeAngle {
    /// The number of steps in a full turn.
    private static let stepsPerTurn = 65536.0

    /// Returns an angle part of the way between two others, going the short way round (`LerpAngle`).
    ///
    /// ```swift
    /// QuakeAngle.interpolate(from: 350, to: 10, fraction: 0.5)  // 360
    /// ```
    ///
    /// - Parameters:
    ///   - from: The angle at fraction 0, in degrees.
    ///   - to: The angle at fraction 1, in degrees, at most one turn from `from`.
    ///   - fraction: How far to go, from 0 to 1.
    /// - Returns: The angle in degrees, which can lie outside 0 to 360.
    public static func interpolate(from: Float, to: Float, fraction: Float) -> Float {
        var target = to
        if target - from > 180 { target -= 360 }
        if target - from < -180 { target += 360 }
        return from + fraction * (target - from)
    }

    /// Returns the difference of two angles without rounding it to a step (`AngleSubtract`).
    ///
    /// ```swift
    /// QuakeAngle.subtract(350, 10)  // -20
    /// ```
    ///
    /// - Parameters:
    ///   - first: The angle to subtract from, in degrees.
    ///   - second: The angle to subtract, in degrees.
    /// - Returns: The difference, from -180 to 180. One too large for a turn to change is returned as it is.
    public static func subtract(_ first: Float, _ second: Float) -> Float {
        var angle = first - second
        // id's loops never end once a turn is lost to rounding.
        while angle > 180, angle - 360 != angle { angle -= 360 }
        while angle < -180, angle + 360 != angle { angle += 360 }
        return angle
    }

    /// Returns an angle between 0 and 360, rounded down to a step (`AngleMod`, `AngleNormalize360`).
    ///
    /// ```swift
    /// QuakeAngle.quantized(-90)  // 270
    /// ```
    ///
    /// - Parameter angle: Any angle in degrees.
    /// - Returns: The angle, at least 0 and less than 360.
    public static func quantized(_ angle: Float) -> Float {
        let step = Int32(truncatingLikeX86: Double(angle) * (stepsPerTurn / 360)) & 0xFFFF
        return Float((360 / stepsPerTurn) * Double(step))
    }

    /// Returns an angle between -180 and 180, rounded to a step (`AngleNormalize180`).
    ///
    /// ```swift
    /// QuakeAngle.normalized180(270)  // -90
    /// ```
    ///
    /// - Parameter angle: Any angle in degrees.
    /// - Returns: The angle, more than -180 and at most 180.
    public static func normalized180(_ angle: Float) -> Float {
        let angle = quantized(angle)
        return angle > 180 ? angle - 360 : angle
    }

    /// Returns the difference of two angles rounded to a step (`AngleDelta`).
    ///
    /// ```swift
    /// let turn = QuakeAngle.delta(view.yaw, idealYaw)
    /// ```
    ///
    /// - Parameters:
    ///   - first: The angle to subtract from, in degrees.
    ///   - second: The angle to subtract, in degrees.
    /// - Returns: The difference, more than -180 and at most 180.
    public static func delta(_ first: Float, _ second: Float) -> Float {
        normalized180(first - second)
    }

    /// Returns an angle as the step number the network protocol sends (`ANGLE2SHORT`, `q_shared.h`).
    ///
    /// ```swift
    /// QuakeAngle.short(90)  // 16384
    /// ```
    ///
    /// - Parameter degrees: Any angle in degrees.
    /// - Returns: The step, from 0 to 65,535.
    public static func short(_ degrees: Float) -> UInt16 {
        UInt16(truncatingIfNeeded: Int32(truncatingLikeX86: Double(degrees * 65536 / 360)))
    }

    /// Returns the angle of a step number (`SHORT2ANGLE`, `q_shared.h`).
    ///
    /// ```swift
    /// QuakeAngle.degrees(short: 16384)  // 90
    /// ```
    ///
    /// - Parameter short: The step, from 0 to 65,535.
    /// - Returns: The angle in degrees.
    public static func degrees(short: UInt16) -> Float {
        Float(Double(short) * (360 / stepsPerTurn))
    }

    /// Returns the sine and cosine of an angle, worked out in double precision as C's `sin` and `cos` are.
    ///
    /// - Parameter radians: The angle in radians.
    /// - Returns: Both values, rounded to single precision.
    static func sineAndCosine(radians: Float) -> (sine: Float, cosine: Float) {
        (Float(sin(Double(radians))), Float(cos(Double(radians))))
    }
}

extension Int32 {
    /// Creates an integer from a number with its fraction cut off, as C's cast does on the x86 processors id
    /// shipped for.
    ///
    /// Swift's own conversion stops the program when the value doesn't fit. This one gives `Int32.min`.
    ///
    /// ```swift
    /// Int32(truncatingLikeX86: -1.9)  // -1
    /// Int32(truncatingLikeX86: 1e30)  // -2147483648
    /// ```
    ///
    /// - Parameter value: The number to convert, which can be infinite or not a number.
    public init(truncatingLikeX86 value: Double) {
        self = Int32(exactly: value.rounded(.towardZero)) ?? .min
    }
}
