// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation

/// The froxel volume's grid: its size, where its slices lie, and the ray through each column (doc D-21).
///
/// The grid follows the main view: ``width`` columns by ``height`` rows across the view's frustum, and ``depth``
/// slices along it. Slice 0 runs from the viewer to ``near``; the rest grow evenly in the logarithm of depth from
/// ``near`` to ``far``, so near slices are thin and far ones thick. Depth is measured along the view's forward axis,
/// which is a vertex's clip-space w, so a surface finds its slice from its own w. The shader
/// (`Shaders/FogVolume.metal`) works the same formulas in the same order.
///
/// ```swift
/// let slice = FroxelGrid.slice(ofDepth: 300)      // about 33.9
/// let end = FroxelGrid.depth(ofSlice: 34)         // a little over 300
/// let ray = view.ray(through: SIMD2(0.5, 0.5))    // the forward axis
/// ```
public enum FroxelGrid {
    /// The number of columns across the view.
    public static let width = 160

    /// The number of rows down the view.
    public static let height = 90

    /// The number of slices along the view.
    public static let depth = 64

    /// The depth where slice 0 ends, in world units.
    public static let near: Float = 8

    /// The depth where the last slice ends, in world units; fog beyond it gathers no more light.
    public static let far: Float = 8192

    /// Returns the depth where a slice boundary lies: boundary `k` is where slice `k - 1` ends and slice `k` starts.
    ///
    /// A fractional boundary lies between the two, evenly in depth in slice 0 and in its logarithm beyond.
    ///
    /// - Parameters:
    ///   - slice: The boundary, 0 to ``depth``.
    ///   - near: The depth where slice 0 ends.
    ///   - far: The depth where the last slice ends.
    /// - Returns: The depth, in world units.
    public static func depth(ofSlice slice: Float, near: Float = near, far: Float = far) -> Float {
        if slice <= 1 { return slice * near }
        return near * exp2((slice - 1) / Float(depth - 1) * log2(far / near))
    }

    /// Returns the slice coordinate of a depth: the inverse of ``depth(ofSlice:near:far:)``, held from 0 to
    /// ``depth``.
    ///
    /// - Parameters:
    ///   - depth: The depth along the view's forward axis, in world units.
    ///   - near: The depth where slice 0 ends.
    ///   - far: The depth where the last slice ends.
    /// - Returns: The slice coordinate: its whole part is the slice, its fraction how far through it.
    public static func slice(ofDepth depth: Float, near: Float = near, far: Float = far) -> Float {
        if depth <= near { return max(depth, 0) / near }
        return min(1 + Float(Self.depth - 1) * (log2(depth / near) / log2(far / near)), Float(Self.depth))
    }
}

/// The view the froxel grid follows: the viewer's origin and axes, and the tangents of half its fields of view.
///
/// The planner makes one for the frame's main view (``FroxelFrame``); ``FroxelUniforms/setView(_:previous:)``
/// writes it for the kernels.
///
/// ```swift
/// let view = FroxelView(rendered.parameters)
/// let point = view.origin + view.ray(through: SIMD2(0.25, 0.5)) * 300
/// ```
public struct FroxelView: Equatable, Sendable {
    /// The viewer's origin, in world units.
    public var origin: Vector3

    /// The view's forward axis.
    public var forward: Vector3

    /// The view's left axis.
    public var left: Vector3

    /// The view's up axis.
    public var up: Vector3

    /// The tangents of half the horizontal and vertical fields of view.
    public var tangents: SIMD2<Float>

    /// Creates a view from its origin, axes and tangents.
    ///
    /// - Parameters:
    ///   - origin: The viewer's origin.
    ///   - axis: The viewer's forward, left and up axes.
    ///   - tangents: The tangents of half the horizontal and vertical fields of view.
    public init(origin: Vector3, axis: Axis, tangents: SIMD2<Float>) {
        self.origin = origin
        forward = axis.forward
        left = axis.left
        up = axis.up
        self.tangents = tangents
    }

    /// Creates the view of a scene's view.
    ///
    /// id's projection is symmetric (`R_SetupProjection`, `tr_main.c`), so half of each field of view is enough.
    ///
    /// - Parameter parameters: The view, with its fields of view in degrees.
    public init(_ parameters: ViewParameters) {
        let half = parameters.fieldOfView * (Float.pi / 360)
        self.init(
            origin: parameters.origin, axis: parameters.axis, tangents: SIMD2(Float(tan(half.x)), Float(tan(half.y))))
    }

    /// Returns the ray from the viewer through a place on the view, scaled so that its forward part is 1.
    ///
    /// A point at depth `d` along the ray is `origin + ray * d`.
    ///
    /// - Parameter place: The place, x from 0 at the left to 1 at the right, y from 0 at the top to 1 at the bottom.
    /// - Returns: The ray.
    public func ray(through place: SIMD2<Float>) -> Vector3 {
        let x = place.x * 2 - 1
        let y = 1 - place.y * 2
        return forward - left * (x * tangents.x) + up * (y * tangents.y)
    }
}
