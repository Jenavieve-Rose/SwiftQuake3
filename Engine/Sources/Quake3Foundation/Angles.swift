// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// A view or model orientation as three angles in degrees.
///
/// id stores the angles in a vector indexed by `PITCH`, `YAW` and `ROLL`. Here they have names, so angles
/// can't be mixed up with positions. Turn them into directions with ``vectors``, or into an ``Axis`` to move
/// many points.
///
/// ```swift
/// let forward = Angles(pitch: 0, yaw: 90, roll: 0).vectors.forward  // north: about (0, 1, 0)
/// ```
public struct Angles: Equatable, Sendable {
    /// The rotation up or down in degrees.
    ///
    /// Positive looks down.
    public var pitch: Float

    /// The rotation about the vertical axis in degrees.
    ///
    /// 0 faces along x, and positive turns left, towards y.
    public var yaw: Float

    /// The rotation about the forward direction in degrees.
    public var roll: Float

    /// Creates angles.
    ///
    /// - Parameters:
    ///   - pitch: The rotation up or down in degrees. Positive looks down.
    ///   - yaw: The rotation about the vertical axis in degrees.
    ///   - roll: The rotation about the forward direction in degrees.
    public init(pitch: Float, yaw: Float, roll: Float) {
        self.pitch = pitch
        self.yaw = yaw
        self.roll = roll
    }

    /// Creates the angles that face along a direction, with no roll (`vectoangles`, `q_math.c`).
    ///
    /// ```swift
    /// let aim = Angles(direction: target - eye)
    /// ```
    ///
    /// - Parameter direction: The direction, of any length. Zero counts as straight down. The pitch comes out
    ///   between -360 and 0, and the yaw between 0 and 360.
    public init(direction: Vector3) {
        guard direction.x != 0 || direction.y != 0 else {
            self.init(pitch: direction.z > 0 ? -90 : -270, yaw: 0, roll: 0)
            return
        }
        var yaw: Float = direction.y > 0 ? 90 : 270
        if direction.x != 0 { yaw = Self.degrees(direction.y, over: direction.x) }
        if yaw < 0 { yaw += 360 }
        let horizontal = (direction.x * direction.x + direction.y * direction.y).squareRoot()
        var pitch = Self.degrees(direction.z, over: horizontal)
        if pitch < 0 { pitch += 360 }
        self.init(pitch: -pitch, yaw: yaw, roll: 0)
    }

    /// The directions an observer with these angles calls forward, right and up (`AngleVectors`, `q_math.c`).
    public var vectors: (forward: Vector3, right: Vector3, up: Vector3) {
        let (sinYaw, cosYaw) = Self.sineAndCosine(degrees: yaw)
        let (sinPitch, cosPitch) = Self.sineAndCosine(degrees: pitch)
        let (sinRoll, cosRoll) = Self.sineAndCosine(degrees: roll)
        let forward = Vector3(cosPitch * cosYaw, cosPitch * sinYaw, -sinPitch)
        let right = Vector3(
            -sinRoll * sinPitch * cosYaw + -cosRoll * -sinYaw,
            -sinRoll * sinPitch * sinYaw + -cosRoll * cosYaw,
            -sinRoll * cosPitch
        )
        let up = Vector3(
            cosRoll * sinPitch * cosYaw + -sinRoll * -sinYaw,
            cosRoll * sinPitch * sinYaw + -sinRoll * cosYaw,
            cosRoll * cosPitch
        )
        return (forward, right, up)
    }

    /// Returns the angle whose tangent is a quotient, in degrees.
    ///
    /// - Parameters:
    ///   - opposite: The numerator.
    ///   - adjacent: The denominator.
    /// - Returns: The angle, from -180 to 180.
    private static func degrees(_ opposite: Float, over adjacent: Float) -> Float {
        Float(atan2(Double(opposite), Double(adjacent)) * 180 / Double.pi)
    }

    /// Returns the sine and cosine of an angle in degrees.
    ///
    /// - Parameter degrees: The angle.
    /// - Returns: Both values. The angle in radians is rounded to single precision first, as id's is.
    private static func sineAndCosine(degrees: Float) -> (sine: Float, cosine: Float) {
        QuakeAngle.sineAndCosine(radians: Float(Double(degrees) * (Double.pi * 2 / 360)))
    }
}
