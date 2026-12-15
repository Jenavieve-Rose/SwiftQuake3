// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation

/// The angle arithmetic of the game modules, done as the retail bytecode does it (`q_math.c`, `q_shared.h`).
///
/// The bytecode compiler gives `double` the size of `float`, so every sum is in single precision, but it keeps a
/// constant at full precision until it writes it out: `M_PI*2/360` is worked out in double and then rounded once.
/// Sines, cosines, arc tangents and square roots are calls to the engine, which works in double and returns a
/// float. These functions do the same, so that a native module moves a player exactly as the bytecode does.
/// `Vector3`'s own `dot`, `cross`, `length` and `normalize()` already take id's steps in id's order.
///
/// ```swift
/// let (forward, right, _) = GameMath.directions(of: player.viewAngles)
/// let yaw = GameMath.angles(of: velocity).y
/// ```
public enum GameMath {
    /// π rounded once to a float (`M_PI`), one unit in the last place above Swift's `Float.pi`, which rounds down.
    public static let pi = Float(Double.pi)

    /// The radians in a degree, worked out in double and rounded once (`M_PI*2 / 360`).
    public static let radiansPerDegree = Float(Double.pi * 2 / 360)

    /// The degrees in one step of a 16-bit angle, 360/65,536 (`SHORT2ANGLE`).
    public static let degreesPerShort = Float(360.0 / 65536)

    /// The 16-bit steps in a degree, worked out in double and rounded once (`65536 / 360.0`).
    public static let shortsPerDegree = Float(65536 / 360.0)

    /// Returns the sine of `radians`, as the engine's `sin` call gives it to a module.
    ///
    /// - Parameter radians: The angle in radians.
    /// - Returns: The sine, worked out in double and rounded to a float.
    public static func sine(_ radians: Float) -> Float { Float(sin(Double(radians))) }

    /// Returns the cosine of `radians`, as the engine's `cos` call gives it to a module.
    ///
    /// - Parameter radians: The angle in radians.
    /// - Returns: The cosine, worked out in double and rounded to a float.
    public static func cosine(_ radians: Float) -> Float { Float(cos(Double(radians))) }

    /// Returns the angle of the point (`x`, `y`) from the x axis, as the engine's `atan2` call gives it.
    ///
    /// - Parameters:
    ///   - y: The point's distance along the y axis.
    ///   - x: The point's distance along the x axis.
    /// - Returns: The angle in radians, from -π to π, worked out in double and rounded to a float.
    public static func arcTangent(_ y: Float, _ x: Float) -> Float { Float(atan2(Double(y), Double(x))) }

    /// Returns the angle whose cosine is `value`, as the engine's `acos` call gives it to a module.
    ///
    /// - Parameter value: The cosine, from -1 to 1.
    /// - Returns: The angle in radians, from 0 to π, worked out in double and rounded to a float.
    public static func arcCosine(_ value: Float) -> Float { Float(acos(Double(value))) }

    /// Returns the tangent of `radians` as a module's `tan` works it out: the engine's sine over its cosine,
    /// divided in single precision (`tan`, `bg_lib.c`).
    ///
    /// - Parameter radians: The angle in radians.
    /// - Returns: The tangent.
    public static func tangent(_ radians: Float) -> Float { sine(radians) / cosine(radians) }

    /// Returns the forward, right and up directions of a view (`AngleVectors`, `q_math.c`).
    ///
    /// Pitch turns down from level, yaw turns left from the x axis and roll leans right. Each product is taken in
    /// id's order, so the directions are the bytecode's to the last bit.
    ///
    /// ```swift
    /// let (forward, _, _) = GameMath.directions(of: Vector3(0, 90, 0))  // about (0, 1, 0)
    /// ```
    ///
    /// - Parameter angles: Pitch, yaw and roll, in degrees.
    /// - Returns: The three directions, each one unit long.
    public static func directions(of angles: Vector3) -> (forward: Vector3, right: Vector3, up: Vector3) {
        let yaw = angles.y * radiansPerDegree
        let sinYaw = sine(yaw)
        let cosYaw = cosine(yaw)
        let pitch = angles.x * radiansPerDegree
        let sinPitch = sine(pitch)
        let cosPitch = cosine(pitch)
        let roll = angles.z * radiansPerDegree
        let sinRoll = sine(roll)
        let cosRoll = cosine(roll)
        let forward = Vector3(cosPitch * cosYaw, cosPitch * sinYaw, -sinPitch)
        let right = Vector3(
            -1 * sinRoll * sinPitch * cosYaw + -1 * cosRoll * -sinYaw,
            -1 * sinRoll * sinPitch * sinYaw + -1 * cosRoll * cosYaw,
            -1 * sinRoll * cosPitch
        )
        let up = Vector3(
            cosRoll * sinPitch * cosYaw + -sinRoll * -sinYaw,
            cosRoll * sinPitch * sinYaw + -sinRoll * cosYaw,
            cosRoll * cosPitch
        )
        return (forward, right, up)
    }

    /// Returns the view angles that look along `direction` (`vectoangles`, `q_math.c`).
    ///
    /// Straight up is a pitch of -90 and straight down 90 (stored as -270); the roll is always 0.
    ///
    /// ```swift
    /// GameMath.angles(of: Vector3(0, 0, 1))  // (-90, 0, 0)
    /// ```
    ///
    /// - Parameter direction: The direction, of any length.
    /// - Returns: The pitch, negated, from -360 to 0; the yaw from 0 to 360; and 0.
    public static func angles(of direction: Vector3) -> Vector3 {
        var yaw: Float
        var pitch: Float
        if direction.y == 0 && direction.x == 0 {
            yaw = 0
            pitch = direction.z > 0 ? 90 : 270
        } else {
            if direction.x != 0 {
                yaw = arcTangent(direction.y, direction.x) * 180 / pi
            } else {
                yaw = direction.y > 0 ? 90 : 270
            }
            if yaw < 0 { yaw += 360 }
            let forward = (direction.x * direction.x + direction.y * direction.y).squareRoot()
            pitch = arcTangent(direction.z, forward) * 180 / pi
            if pitch < 0 { pitch += 360 }
        }
        return Vector3(-pitch, yaw, 0)
    }

    /// Returns the yaw that looks along `direction` (`vectoyaw`, `g_utils.c`).
    ///
    /// ```swift
    /// GameMath.yaw(of: Vector3(0, -1, 5))  // 270
    /// ```
    ///
    /// - Parameter direction: The direction, of any length; only its x and y count.
    /// - Returns: The yaw from 0 up to 360, and 0 for a direction straight up or down.
    public static func yaw(of direction: Vector3) -> Float {
        guard direction.y != 0 || direction.x != 0 else { return 0 }
        var yaw: Float
        if direction.x != 0 {
            yaw = arcTangent(direction.y, direction.x) * 180 / pi
        } else {
            yaw = direction.y > 0 ? 90 : 270
        }
        if yaw < 0 { yaw += 360 }
        return yaw
    }

    /// Returns an angle as a 16-bit step, 65,536 to a turn (`ANGLE2SHORT`, `q_shared.h`).
    ///
    /// The bytecode multiplies by 65,536 then divides by 360, in single precision, and keeps the low 16 bits.
    ///
    /// ```swift
    /// GameMath.angleToShort(90)   // 16384
    /// GameMath.angleToShort(-90)  // 49152
    /// ```
    ///
    /// - Parameter degrees: The angle in degrees.
    /// - Returns: The step, from 0 to 65,535.
    public static func angleToShort(_ degrees: Float) -> Int32 {
        Int32(truncating: degrees * 65536 / 360) & 65535
    }

    /// Returns `degrees` turned into the range from 0 up to 360, in steps of a 16-bit angle (`AngleNormalize360`).
    ///
    /// - Parameter degrees: The angle; out of the range of a 32-bit whole number after scaling, it is undefined.
    /// - Returns: The angle from 0 up to but not including 360.
    public static func normalized360(_ degrees: Float) -> Float {
        degreesPerShort * Float(Int32(truncating: degrees * shortsPerDegree) & 65535)
    }

    /// Returns `degrees` turned into the range above -180 up to 180 (`AngleNormalize180`).
    ///
    /// - Parameter degrees: The angle.
    /// - Returns: The angle, above -180 and at most 180.
    public static func normalized180(_ degrees: Float) -> Float {
        let angle = normalized360(degrees)
        return angle > 180 ? angle - 360 : angle
    }

    /// Returns `vector` with each part cut toward zero to a whole number (`SnapVector` in a module).
    ///
    /// The bytecode's macro casts to `int`, unlike the engine's `trap_SnapVector`, which rounds to the nearest.
    ///
    /// - Parameter vector: The vector to cut.
    /// - Returns: The vector with whole parts.
    public static func truncated(_ vector: Vector3) -> Vector3 {
        Vector3(
            Float(Int32(truncating: vector.x)), Float(Int32(truncating: vector.y)), Float(Int32(truncating: vector.z)))
    }

    /// Returns `vector` with each part rounded to the nearest whole number, halves to even (`trap_SnapVector`).
    ///
    /// - Parameter vector: The vector to round.
    /// - Returns: The vector with whole parts.
    public static func snapped(_ vector: Vector3) -> Vector3 { vector.rounded(.toNearestOrEven) }
}

extension Int32 {
    /// Creates a whole number from `value` cut toward zero, as a C cast from `float` to `int` does on arm64.
    ///
    /// A value out of range becomes the nearest limit and a NaN becomes 0, as the `fcvtzs` instruction gives,
    /// where Swift's own conversion would stop the program.
    ///
    /// ```swift
    /// Int32(truncating: -2.75)  // -2
    /// ```
    ///
    /// - Parameter value: The number to cut.
    init(truncating value: Float) {
        if value.isNaN {
            self = 0
        } else if value >= 2_147_483_648 {
            self = .max
        } else if value < -2_147_483_648 {
            self = .min
        } else {
            self = Int32(value)
        }
    }
}
