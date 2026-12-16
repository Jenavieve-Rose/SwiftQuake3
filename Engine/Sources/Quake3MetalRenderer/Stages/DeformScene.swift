// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// What a batch's vertex deforms read besides its vertices: the time, the viewer and the entity
/// (`tess.shaderTime`, `backEnd.refdef`, `backEnd.viewParms` and `backEnd.currentEntity`, as
/// `RB_DeformTessGeometry` in `tr_shade_calc.c` finds them).
///
/// The planner makes one for each batch from the view and the entity being drawn; the deform trace builds them
/// from its script. Directions are in the world unless a member says otherwise: the batch's vertices are in the
/// entity's own space, which ``entityAxis`` and ``entityOrigin`` place in the world.
///
/// ```swift
/// var scene = DeformScene(time: 1.5, viewTime: 1500)
/// scene.viewAxis = parameters.axis
/// try DeformMaths.deform(&vertices, indexes: &indexes, material: material, scene: scene, notices: &notices)
/// ```
public struct DeformScene: Equatable, Sendable {
    /// The material's time in seconds (`tess.shaderTime`), which waves and noise read.
    public var time: Float

    /// The view's time in milliseconds (`backEnd.refdef.time`), which bulges read.
    public var viewTime: Int32

    /// The viewer's axes (`backEnd.viewParms.or.axis`), which sprites turn to face.
    public var viewAxis = Axis.identity

    /// A Boolean value that indicates whether the view is seen in a mirror, which turns sprites the other way.
    public var isMirror = false

    /// A Boolean value that indicates whether the batch is the world's, whose space is the world's own.
    public var isWorld = true

    /// The entity's axes (`backEnd.or.axis`); the identity for the world.
    public var entityAxis = Axis.identity

    /// The entity's origin in the world (`backEnd.or.origin`); zero for the world.
    public var entityOrigin = Vector3.zero

    /// A Boolean value that indicates whether the entity's axes are scaled (`nonNormalizedAxes`), so sprites
    /// shrink to cancel the scale.
    public var hasUnnormalisedAxes = false

    /// The height of the ground the entity's planar shadow falls on (`shadowPlane`).
    public var shadowPlane: Float = 0

    /// The direction the entity's light comes from, in the entity's space (`lightDir`), for planar shadows.
    public var lightDirection = Vector3.zero

    /// The view's eight texts of up to 32 bytes (`refdef.text`), for `deformVertexes text0` to `text7`; each
    /// ends at its first zero.
    public var texts = [UInt8](repeating: 0, count: 256)

    /// Creates a scene of the world seen without turning, with no entity and empty texts.
    ///
    /// - Parameters:
    ///   - time: The material's time in seconds.
    ///   - viewTime: The view's time in milliseconds.
    public init(time: Float, viewTime: Int32) {
        self.time = time
        self.viewTime = viewTime
    }

    /// Returns one of the view's texts as bytes, up to its first zero.
    ///
    /// - Parameter number: The text's number, 0 to 7.
    /// - Returns: The bytes.
    func text(_ number: Int) -> [UInt8] {
        let start = min(max(number, 0), 7) * 32
        return Array(texts[start..<start + 32].prefix { $0 != 0 })
    }

    /// Returns a world direction in the entity's space (`GlobalVectorToLocal`), or the direction itself for the
    /// world.
    ///
    /// - Parameter direction: The direction in the world.
    /// - Returns: The direction in the batch's space.
    func local(_ direction: Vector3) -> Vector3 {
        guard !isWorld else { return direction }
        return Vector3(direction.dot(entityAxis.forward), direction.dot(entityAxis.left), direction.dot(entityAxis.up))
    }
}
