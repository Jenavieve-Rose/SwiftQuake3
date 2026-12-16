// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// The conversion from Quake's world axes to the audio engine's.
///
/// Quake's world has x forward, y to the left and z up (`q_shared.h`). The audio engine, like SceneKit, has x to the
/// right, y up and z towards the listener, so a direction facing away from the listener is −z. A point keeps its
/// units: the engine is told how many units make a metre (``unitsPerMeter``) instead.
///
/// ```swift
/// AudioSpace.position(Vector3(64, 0, 0))  // SIMD3(0, 0, −64): 64 units in front
/// let transform = AudioSpace.transform(origin: listenerOrigin, axis: listenerAxis)
/// ```
public enum AudioSpace {
    /// How many Quake units make a metre: a player 56 units tall is taken as 1.75 metres tall.
    ///
    /// The audio engine scales distances, room sizes and the speed of sound by this. Quake has no official scale;
    /// this one makes a player of ordinary height.
    public static let unitsPerMeter = 32.0

    /// Returns a point or a direction on the audio engine's axes.
    ///
    /// - Parameter vector: The point or direction on Quake's axes, in units.
    /// - Returns: The same point or direction: Quake's −y becomes x, z becomes y, and −x becomes z.
    public static func position(_ vector: Vector3) -> SIMD3<Float> {
        SIMD3(-vector.y, vector.z, -vector.x)
    }

    /// Returns the transform that places an object at a point facing along an axis, on the audio engine's axes.
    ///
    /// The columns are the object's right, up and backward directions and its position, as the engine reads a
    /// transform: right is Quake's −left and backward is −forward.
    ///
    /// - Parameters:
    ///   - origin: Where the object is, in Quake units.
    ///   - axis: Which way it faces.
    /// - Returns: The object's transform.
    public static func transform(origin: Vector3, axis: Axis) -> simd_float4x4 {
        let right = position(-axis.left)
        let up = position(axis.up)
        let backward = position(-axis.forward)
        let point = position(origin)
        return simd_float4x4(
            SIMD4(right, 0), SIMD4(up, 0), SIMD4(backward, 0), SIMD4(point, 1))
    }

    /// Returns the Quake vector of a point or direction in PHASE's space: ``position(_:)`` undone.
    ///
    /// ```swift
    /// AudioSpace.vector(AudioSpace.position(Vector3(1, 2, 3)))  // (1, 2, 3)
    /// ```
    ///
    /// - Parameter point: The point or direction in PHASE's axes, before scaling to metres.
    /// - Returns: The same point in Quake's axes.
    public static func vector(_ point: SIMD3<Float>) -> Vector3 {
        Vector3(-point.z, -point.x, point.y)
    }

    /// Returns the transform that places an object at a point without turning it.
    ///
    /// - Parameter origin: Where the object is, in Quake units.
    /// - Returns: The object's transform.
    public static func transform(origin: Vector3) -> simd_float4x4 {
        transform(origin: origin, axis: .identity)
    }
}
