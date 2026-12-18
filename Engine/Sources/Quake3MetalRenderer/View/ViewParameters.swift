// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation

/// Where a surface's own space sits in the world while the front end works on it (`orientationr_t`, `tr_local.h`).
///
/// The world's orientation is the identity with the viewer's origin as ``viewOrigin``; a model entity's is its
/// origin and axes, with the viewer's origin carried into the entity's space. The back end turns one into a
/// model-view matrix (``ViewParameters/modelViewMatrix(for:)``).
///
/// ```swift
/// let world = Orientation.world(viewOrigin: view.origin)
/// let local = world.localPoint(Vector3(10, 0, 0))
/// ```
public struct Orientation: Equatable, Sendable {
    /// The origin of the space, in world units.
    public var origin: Vector3

    /// The space's axes in world space.
    public var axis: Axis

    /// The viewer's origin in the space's own coordinates, which face culling, fog and environment maps use.
    public var viewOrigin: Vector3

    /// Creates an orientation.
    ///
    /// - Parameters:
    ///   - origin: The origin of the space.
    ///   - axis: The space's axes.
    ///   - viewOrigin: The viewer's origin in the space's coordinates.
    public init(origin: Vector3, axis: Axis, viewOrigin: Vector3) {
        self.origin = origin
        self.axis = axis
        self.viewOrigin = viewOrigin
    }

    /// Returns the world's orientation for a viewer (`R_RotateForViewer`, `tr_main.c`).
    ///
    /// - Parameter viewOrigin: The viewer's origin.
    /// - Returns: The identity, with `viewOrigin` as the viewer's.
    public static func world(viewOrigin: Vector3) -> Orientation {
        Orientation(origin: .zero, axis: .identity, viewOrigin: viewOrigin)
    }

    /// Returns a point of the space in world coordinates (`R_LocalPointToWorld`, `tr_main.c`).
    ///
    /// - Parameter local: The point in the space's coordinates.
    /// - Returns: The point in the world.
    public func worldPoint(_ local: Vector3) -> Vector3 {
        Vector3(
            local.x * axis.forward.x + local.y * axis.left.x + local.z * axis.up.x + origin.x,
            local.x * axis.forward.y + local.y * axis.left.y + local.z * axis.up.y + origin.y,
            local.x * axis.forward.z + local.y * axis.left.z + local.z * axis.up.z + origin.z
        )
    }

    /// Returns a world point in the space's coordinates (`R_TransformDlights`, `tr_light.c`).
    ///
    /// - Parameter point: The point in the world.
    /// - Returns: The point's distances along the space's axes from its origin.
    public func localPoint(_ point: Vector3) -> Vector3 {
        let offset = point - origin
        return Vector3(offset.dot(axis.forward), offset.dot(axis.left), offset.dot(axis.up))
    }
}

/// One view of the scene: where it looks from, what it sees, and the planes that bound it (`viewParms_t`).
///
/// ``ViewFrontEnd`` makes one from the client's ``RenderView`` at the start of each view, then fills in what the
/// walk through the world finds: the box of the visible leaves and the far plane fitted to it.
///
/// ```swift
/// let parameters = ViewParameters(origin: origin, axis: axis, fieldOfView: SIMD2(90, 73.74),
///                                 viewport: SIMD4(0, 0, 640, 480))
/// parameters.frustum.count  // 4
/// ```
public struct ViewParameters: Equatable, Sendable {
    /// The viewer's origin, in world units.
    public var origin: Vector3

    /// The viewer's axes: forward, left and up.
    public var axis: Axis

    /// The point whose cluster decides which leaves are potentially visible.
    public var visibilityOrigin: Vector3

    /// The horizontal and vertical fields of view, in degrees.
    public var fieldOfView: SIMD2<Float>

    /// The viewport: x, y, width and height in pixels, with y counted up from the bottom of the screen as
    /// OpenGL does.
    public var viewport: SIMD4<Int32>

    /// A Boolean value that indicates whether the view looks through a portal or mirror.
    public var isPortal = false

    /// A Boolean value that indicates whether the view is reflected in a mirror, which turns its faces round.
    public var isMirror = false

    /// The plane of the portal a portal view looks through, facing into what it shows; points behind it are cut
    /// away (`portalPlane`). `nil` for a view that isn't a portal's.
    public var portalPlane: Plane?

    /// The four planes that bound the view: right, left, bottom and top, facing in.
    public private(set) var frustum: [Plane] = []

    /// The distance of the far plane, fitted to the visible leaves (`SetFarClip`).
    public var farDistance: Float = 0

    /// The box around every visible leaf, or ``Bounds/empty`` before the walk.
    public var visibleBounds = Bounds.empty

    /// Creates a view and its frustum (`R_SetupFrustum`, `tr_main.c`).
    ///
    /// - Parameters:
    ///   - origin: The viewer's origin.
    ///   - axis: The viewer's axes.
    ///   - fieldOfView: The horizontal and vertical fields of view in degrees.
    ///   - viewport: The viewport, its y counted from the bottom.
    public init(origin: Vector3, axis: Axis, fieldOfView: SIMD2<Float>, viewport: SIMD4<Int32>) {
        self.origin = origin
        self.axis = axis
        visibilityOrigin = origin
        self.fieldOfView = fieldOfView
        self.viewport = viewport
        frustum = [
            Self.side(origin, axis.forward, axis.left, fieldOfView.x, 1),
            Self.side(origin, axis.forward, axis.left, fieldOfView.x, -1),
            Self.side(origin, axis.forward, axis.up, fieldOfView.y, 1),
            Self.side(origin, axis.forward, axis.up, fieldOfView.y, -1),
        ]
    }

    /// Widens the frustum on every side, keeping the field of view the picture is drawn with.
    ///
    /// Late latching (`r_lateLatch`, ``LatchedView``) turns the picture by up to ``LatchedView/limit`` after the
    /// view is culled; culling with the wider frustum keeps what the turn brings into the picture.
    ///
    /// - Parameter degrees: The angle to add on each side, in degrees.
    public mutating func widenFrustum(byDegrees degrees: Float) {
        let wider = fieldOfView + SIMD2(repeating: 2 * degrees)
        frustum = [
            Self.side(origin, axis.forward, axis.left, wider.x, 1),
            Self.side(origin, axis.forward, axis.left, wider.x, -1),
            Self.side(origin, axis.forward, axis.up, wider.y, 1),
            Self.side(origin, axis.forward, axis.up, wider.y, -1),
        ]
    }

    /// Returns one plane of the frustum, tilted from the view's forward axis by half the field of view.
    ///
    /// id works the angle in double precision and keeps its sine and cosine as floats.
    ///
    /// - Parameters:
    ///   - origin: The view's origin, which every plane passes through.
    ///   - forward: The view's forward axis.
    ///   - across: The axis the plane leans along: left for the side planes, up for the others.
    ///   - degrees: The field of view along `across`.
    ///   - sign: 1 for the plane on the side of `across`, -1 for the opposite one.
    /// - Returns: The plane, slanted.
    private static func side(_ origin: Vector3, _ forward: Vector3, _ across: Vector3, _ degrees: Float, _ sign: Float)
        -> Plane
    {
        let angle = Double(degrees / 180) * Double.pi * 0.5
        let sine = Float(sin(angle))
        let cosine = sign * Float(cos(angle))
        let normal = forward * sine + across * cosine
        return Plane(slantedNormal: normal, distance: origin.dot(normal))
    }

    /// Fits the far plane to the farthest corner of the visible leaves' box (`SetFarClip`, `tr_main.c`).
    ///
    /// - Parameter hasWorld: `false` for a view without the world, whose far plane is 2048 units away.
    mutating func fitFarPlane(hasWorld: Bool) {
        guard hasWorld else {
            farDistance = 2048
            return
        }
        var farthest: Float = 0
        for corner in 0..<8 {
            let point = Vector3(
                corner & 1 != 0 ? visibleBounds.minimum.x : visibleBounds.maximum.x,
                corner & 2 != 0 ? visibleBounds.minimum.y : visibleBounds.maximum.y,
                corner & 4 != 0 ? visibleBounds.minimum.z : visibleBounds.maximum.z
            )
            let offset = point - origin
            let distance = offset.x * offset.x + offset.y * offset.y + offset.z * offset.z
            if distance > farthest { farthest = distance }
        }
        farDistance = farthest.squareRoot()
    }
}
