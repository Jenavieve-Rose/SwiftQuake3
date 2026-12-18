// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// The view a frame may turn just before the GPU gets it, by the mouse movement that came after the frame took its
/// events (late latching, `r_lateLatch`).
///
/// The planner makes one for the first view of the world in a frame, the player's own, when the client said the
/// mouse turns it (``ViewLatch/basis()``), and lists the transforms that place things in that view. The weapon
/// (drawn in its own depth range), flares, 2D and every other view are left out: they stay where the frame put
/// them. As the encoder copies the frame to the GPU it asks the ``ViewLatch`` how far the view has turned since
/// and turns those transforms by it (``turned(_:by:)``): the camera turns about its own origin, as the next frame
/// will turn it. Nothing the GPU computes from the view's position changes, and the game's angles are untouched.
///
/// ```swift
/// if let latch = plan.latch, let viewLatch {
///     plan.transforms = latch.turned(plan.transforms, by: viewLatch.turn(since: latch.basis, limit: LatchedView.limit))
/// }
/// ```
public struct LatchedView: Sendable {
    /// The most the view turns either way, in degrees; the frustum is widened by as much on every side.
    public static let limit: Float = 5

    /// The view's index in ``FramePlan/views``.
    public var view: Int

    /// The pointer movement and rates the frame was made with.
    public var basis: ViewLatch.Basis

    /// The view's projection, from its eye space to clip space.
    public var projection: simd_float4x4

    /// The view's origin in world units.
    public var origin: Vector3

    /// The view's axes.
    public var axis: Axis

    /// The indexes in ``FramePlan/transforms`` of the transforms that place things in the view.
    public var transforms: [Int] = []

    /// Returns the frame's transforms with the view's turned by a yaw and pitch.
    ///
    /// The view turns about the world's up axis by the yaw, then about its own left axis by the pitch, as
    /// `CL_MouseMove` (`cl_input.c`) turns the view angles. Each of the view's transforms, clip from model, is
    /// multiplied on the left by the projection times the turn in eye space times the projection's inverse.
    ///
    /// - Parameters:
    ///   - all: The frame's transforms.
    ///   - turn: The yaw then the pitch to add, in degrees; positive yaw turns left and positive pitch looks down.
    /// - Returns: The transforms, the view's turned; `all` itself when the turn is zero.
    public func turned(_ all: [simd_float4x4], by turn: SIMD2<Float>) -> [simd_float4x4] {
        guard turn != .zero, !transforms.isEmpty else { return all }
        let up = Vector3(0, 0, 1)
        var turned = Axis(
            forward: axis.forward.rotated(about: up, degrees: turn.x),
            left: axis.left.rotated(about: up, degrees: turn.x), up: axis.up.rotated(about: up, degrees: turn.x))
        turned = Axis(
            forward: turned.forward.rotated(about: turned.left, degrees: turn.y), left: turned.left,
            up: turned.up.rotated(about: turned.left, degrees: turn.y))
        let before = Calibration.viewMatrix(origin: origin, axis: axis)
        let after = Calibration.viewMatrix(origin: origin, axis: turned)
        let change = projection * after * before.inverse * projection.inverse
        var result = all
        for index in transforms where result.indices.contains(index) { result[index] = change * result[index] }
        return result
    }
}
