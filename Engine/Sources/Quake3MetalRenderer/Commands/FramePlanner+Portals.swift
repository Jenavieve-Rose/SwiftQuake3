// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension FramePlanner {
    /// Returns a portal view's plane in a batch's space, as the vertex stage cuts along it, or a plane that keeps
    /// everything (`RB_BeginDrawingView`, `tr_backend.c`).
    ///
    /// id gave OpenGL the world plane in eye space; a point of the batch at `p` in its own space is at
    /// `origin + p.x·forward + p.y·left + p.z·up` in the world, so the same plane in the batch's space has the
    /// normal's dot products with those axes, and the plane's distance taken from the normal's dot product with
    /// the origin.
    ///
    /// ```swift
    /// let plane = FramePlanner.clipPlane(rendered.parameters.portalPlane, in: orientation)
    /// ```
    ///
    /// - Parameters:
    ///   - plane: The portal view's plane, facing what it keeps, or `nil` outside a portal view.
    ///   - orientation: The batch's space.
    /// - Returns: The plane's normal in *xyz* and its offset in *w*: a point is kept where the dot product plus
    ///   *w* is not negative.
    static func clipPlane(_ plane: Plane?, in orientation: Orientation) -> SIMD4<Float> {
        guard let plane else { return SIMD4(0, 0, 0, 1) }
        let normal = plane.normal
        let axis = orientation.axis
        return SIMD4(
            normal.dot(axis.forward), normal.dot(axis.left), normal.dot(axis.up),
            normal.dot(orientation.origin) - plane.distance)
    }
}
