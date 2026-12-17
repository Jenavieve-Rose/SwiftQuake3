// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`InFieldOfVision`, `BotEntityVisible`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: visibility

extension NativeGame {
    /// The contents a bot sees through only by tracing through their surface: lava, slime and water.
    static let liquidContents = Int32(bitPattern: ContentFlags([.lava, .slime, .water]).rawValue)

    /// Returns `true` if angles are within a field of vision around view angles; otherwise, `false`
    /// (`InFieldOfVision`).
    ///
    /// Pitch and yaw are compared after both are brought into 0 to 360 in 16-bit steps (`AngleMod`); roll is
    /// ignored. id also writes the stepped pitch and yaw back into the caller's `angles`; a caller that keeps them
    /// applies `GameMath.normalized360` to them itself.
    ///
    /// ```swift
    /// if try Self.isInFieldOfVision(viewAngles: view, fieldOfView: 20, angles: ideal) { try botAttack(client) }
    /// ```
    ///
    /// - Parameters:
    ///   - viewAngles: Where the viewer looks, in degrees.
    ///   - fieldOfView: The field's full width, in degrees.
    ///   - angles: The direction to test, in degrees.
    /// - Returns: `true` when both pitch and yaw are within half the field; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    static func isInFieldOfVision(viewAngles: Vector3, fieldOfView: Float, angles: Vector3) throws(EngineError) -> Bool
    {
        for axis in 0..<2 {
            let angle = GameMath.normalized360(viewAngles[axis])
            let target = GameMath.normalized360(angles[axis])
            var difference = target - angle
            if target > angle {
                if difference > 180 { difference -= 360 }
            } else if difference < -180 {
                difference += 360
            }
            if difference > 0 {
                if difference > fieldOfView * 0.5 { return false }
            } else if difference < -fieldOfView * 0.5 {
                return false
            }
        }
        return true
    }

    /// Returns how well a viewer sees an entity, from 0 to 1, through fog and liquids (`BotEntityVisible`).
    ///
    /// The entity must be within the field of vision. Lines are traced to the middle of its box, then to the
    /// bottom and top; a line that reaches the entity counts, reduced by the distance through fog. A viewer in a
    /// liquid looking at an entity out of it traces from the entity, so the liquid's surface doesn't stop the line.
    ///
    /// id's code also halves the visibility when a trace hits a liquid's surface, but the bot AI's trace never
    /// reports contents (`BotAI_Trace` sets them to 0), so that never happens and the port leaves it out.
    ///
    /// ```swift
    /// let visibility = try entityVisibility(
    ///     viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, fieldOfView: 360, entity: other)
    /// ```
    ///
    /// - Parameters:
    ///   - viewer: The viewer's entity number, which the traces pass through.
    ///   - eye: The viewer's eye, in world units.
    ///   - viewAngles: Where the viewer looks, in degrees.
    ///   - fieldOfView: The field's full width, in degrees.
    ///   - entity: The entity's number.
    /// - Returns: 0 when the entity can't be seen, up to 1 when nothing is in the way; 0.95 or more is returned at
    ///   once.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func entityVisibility(viewer: Int, eye: Vector3, viewAngles: Vector3, fieldOfView: Float, entity: Int)
        throws(EngineError) -> Float
    {
        let information = try botEntityInformation(entity)
        var middle = information.origin + (information.mins + information.maxs) * 0.5
        let angles = GameMath.angles(of: middle - eye)
        guard try Self.isInFieldOfVision(viewAngles: viewAngles, fieldOfView: fieldOfView, angles: angles) else {
            return 0
        }
        let eyeContents = try navigationPointContents(eye)
        let isEyeInFog = eyeContents & Int32(bitPattern: ContentFlags.fog.rawValue) != 0
        let isEyeInLiquid = eyeContents & Self.liquidContents != 0
        var best: Float = 0
        for step in 0..<3 {
            var mask = Int32(bitPattern: ContentFlags([.solid, .playerClip]).rawValue)
            var (passing, hit, start, end) = (viewer, entity, eye, middle)
            if try navigationPointContents(middle) & Self.liquidContents != 0 { mask |= Self.liquidContents }
            if isEyeInLiquid {
                if mask & Self.liquidContents == 0 { (passing, hit, start, end) = (entity, viewer, middle, eye) }
                mask ^= Self.liquidContents
            }
            let trace = try botTrace(
                from: start, minimums: .zero, maximums: .zero, to: end, passing: passing, mask: mask)
            if trace.fraction >= 1 || Int(trace.entity) == hit {
                let fogDistance = try fogDistanceSquared(
                    trace.endPosition, eye: eye, middle: middle, viewer: viewer, isEyeInFog: isEyeInFog)
                let scaled = fogDistance * 0.001
                let visibility = 1 / (scaled < 1 ? 1 : scaled)
                if visibility > best { best = visibility }
                if best >= 0.95 { return best }
            }
            if step == 0 {
                middle.z += information.mins.z
            } else if step == 1 {
                middle.z += information.maxs.z - information.mins.z
            }
        }
        return best
    }

    /// Returns the squared distance a line of sight runs through fog, assuming one fog volume holds the viewer, the
    /// entity or both (part of `BotEntityVisible`).
    ///
    /// - Parameters:
    ///   - reached: Where the line of sight stopped.
    ///   - eye: The viewer's eye.
    ///   - middle: The point of the entity being looked at.
    ///   - viewer: The viewer's entity number.
    ///   - isEyeInFog: Whether the eye is in fog.
    /// - Returns: The squared distance through fog, 0 when neither end is in fog.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func fogDistanceSquared(
        _ reached: Vector3, eye: Vector3, middle: Vector3, viewer: Int, isEyeInFog: Bool
    ) throws(EngineError) -> Float {
        let fog = Int32(bitPattern: ContentFlags.fog.rawValue)
        let isOtherInFog = try navigationPointContents(middle) & fog != 0
        if isEyeInFog && isOtherInFog {
            let direction = reached - eye
            return direction.dot(direction)
        }
        if isEyeInFog {
            let trace = try botTrace(
                from: reached, minimums: .zero, maximums: .zero, to: eye, passing: viewer, mask: fog)
            let direction = eye - trace.endPosition
            return direction.dot(direction)
        }
        if isOtherInFog {
            let trace = try botTrace(
                from: eye, minimums: .zero, maximums: .zero, to: reached, passing: viewer, mask: fog)
            let direction = reached - trace.endPosition
            return direction.dot(direction)
        }
        return 0
    }
}
