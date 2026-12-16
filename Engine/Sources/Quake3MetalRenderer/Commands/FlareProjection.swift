// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_main.c`.

import Foundation
import Quake3Foundation

/// A view's matrices as id's back end held them, to place flares in it exactly as `RB_AddFlare` did.
///
/// The Metal matrices the planner draws with are the same maths in another order, which can round differently;
/// a flare's pixel and depth decide whether and where it is drawn, so they come from id's own sums: the world to
/// OpenGL's eye space (`R_RotateForViewer`), OpenGL's projection (`R_SetupProjection`), and
/// `R_TransformModelToClip` and `R_TransformClipToWindow`. Both matrices are column-major, as OpenGL's.
///
/// ```swift
/// let projection = FlareProjection(parameters, zNear: 4)
/// if let (window, eyeZ) = projection.place(flare.origin) { print(window, eyeZ) }
/// ```
struct FlareProjection {
    /// The matrix from the world to OpenGL's eye space (`tr.or.modelMatrix` of the world), column-major.
    let modelMatrix: [Float]

    /// OpenGL's projection (`viewParms.projectionMatrix`), column-major.
    let projectionMatrix: [Float]

    /// The view's viewport: *x* and *y* of its bottom-left corner in the frame, from the bottom, then its width
    /// and height, in pixels.
    let viewport: SIMD4<Int32>

    /// Id's matrix that turns Quake's axes (forward along *x*) into OpenGL's (forward along −*z*), column-major
    /// (`s_flipMatrix`).
    private static let flip: [Float] = [0, 0, -1, 0, -1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1]

    /// Creates the matrices of a view.
    ///
    /// - Parameters:
    ///   - parameters: The view, with its far distance.
    ///   - zNear: The near plane's distance (`r_znear`).
    init(_ parameters: ViewParameters, zNear: Float) {
        let origin = parameters.origin
        let axes = [parameters.axis.forward, parameters.axis.left, parameters.axis.up]
        var viewer = [Float](repeating: 0, count: 16)
        for row in 0..<3 {
            viewer[row] = axes[row].x
            viewer[4 + row] = axes[row].y
            viewer[8 + row] = axes[row].z
            viewer[12 + row] = -origin.x * viewer[row] + -origin.y * viewer[4 + row] + -origin.z * viewer[8 + row]
        }
        viewer[15] = 1
        modelMatrix = Self.multiply(viewer, Self.flip)
        // R_SetupProjection: the tangents in double, as id's C promoted them.
        let fieldOfView = parameters.fieldOfView
        let yMax = Float(Double(zNear) * tan(Double(fieldOfView.y) * Double.pi / 360))
        let xMax = Float(Double(zNear) * tan(Double(fieldOfView.x) * Double.pi / 360))
        let (xMin, yMin) = (-xMax, -yMax)
        let (width, height) = (xMax - xMin, yMax - yMin)
        let zFar = parameters.farDistance
        let depth = zFar - zNear
        var projection = [Float](repeating: 0, count: 16)
        projection[0] = 2 * zNear / width
        projection[8] = (xMax + xMin) / width
        projection[5] = 2 * zNear / height
        projection[9] = (yMax + yMin) / height
        projection[10] = -(zFar + zNear) / depth
        projection[14] = -2 * zFar * zNear / depth
        projection[11] = -1
        projectionMatrix = projection
        viewport = parameters.viewport
    }

    /// Returns a world point's pixel and depth if it is inside the view.
    ///
    /// This is the first half of `RB_AddFlare`. A point on or past an edge of the clip volume, near and far planes included, is outside.
    ///
    /// - Parameter point: The point in the world.
    /// - Returns: The pixel, in the frame's window coordinates from its bottom-left corner, and the depth in eye
    ///   space (negative in front); `nil` when the point is outside the view.
    func place(_ point: Vector3) -> (window: SIMD2<Float>, eyeZ: Float)? {
        let source = [point.x, point.y, point.z]
        var eye = [Float](repeating: 0, count: 4)
        var clip = [Float](repeating: 0, count: 4)
        for row in 0..<4 {
            eye[row] =
                source[0] * modelMatrix[row] + source[1] * modelMatrix[row + 4] + source[2] * modelMatrix[row + 8]
                + 1 * modelMatrix[row + 12]
        }
        for row in 0..<4 {
            clip[row] =
                eye[0] * projectionMatrix[row] + eye[1] * projectionMatrix[row + 4]
                + eye[2] * projectionMatrix[row + 8] + eye[3] * projectionMatrix[row + 12]
        }
        for row in 0..<3 where clip[row] >= clip[3] || clip[row] <= -clip[3] { return nil }
        // R_TransformClipToWindow, rounding in double as id's `(int)( window + 0.5 )`.
        let width = Float(viewport.z)
        let height = Float(viewport.w)
        let x = Float(Int32(Double(0.5 * (1 + clip[0] / clip[3]) * width) + 0.5))
        let y = Float(Int32(Double(0.5 * (1 + clip[1] / clip[3]) * height) + 0.5))
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        return (SIMD2(Float(viewport.x) + x, Float(viewport.y) + y), eye[2])
    }

    /// Returns the product of two column-major matrices in id's order (`myGlMultMatrix`).
    ///
    /// - Parameters:
    ///   - a: The first matrix.
    ///   - b: The second matrix.
    /// - Returns: `a` times `b` in id's index order, which with column-major storage is `b` applied first.
    private static func multiply(_ a: [Float], _ b: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: 16)
        for i in 0..<4 {
            for j in 0..<4 {
                out[i * 4 + j] =
                    a[i * 4 + 0] * b[0 * 4 + j] + a[i * 4 + 1] * b[1 * 4 + j] + a[i * 4 + 2] * b[2 * 4 + j]
                    + a[i * 4 + 3] * b[3 * 4 + j]
            }
        }
        return out
    }
}
