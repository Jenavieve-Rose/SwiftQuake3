// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation
public import Quake3Game

/// The geometry of portals and mirrors: which portal entity a surface belongs to, where its camera is, and how a
/// view is carried through it (`R_GetPortalOrientations`, `R_MirrorPoint` and `R_MirrorVector`, `tr_main.c`).
///
/// A portal surface's plane is matched with the closest portal entity (`RT_PORTALSURFACE`) the client game added:
/// one within 64 units of the plane. An entity whose old origin is its origin makes the surface a mirror, which
/// reflects the view in the plane; any other makes it a window onto its camera, the old origin, turned by the
/// entity's axes and optionally rotating. The view through it starts from the viewer's position and axes carried
/// from the surface's frame to the camera's.
///
/// ```swift
/// if let portal = PortalMaths.orientations(plane: plane, entity: nil, entities: scene, time: view.time) {
///     let eye = PortalMaths.mirrorPoint(view.origin, surface: portal.surface, camera: portal.camera)
/// }
/// ```
public enum PortalMaths {
    /// How far a portal entity may be from a surface's plane and still belong to it, in world units.
    static let matchingDistance: Float = 64

    /// A portal's two frames and what the view through it sees.
    public struct Portal: Equatable, Sendable {
        /// The surface's frame: its origin on the plane and its axes, the first along the plane's normal.
        public var surface: Orientation

        /// The camera's frame, whose first axis looks out of the camera.
        public var camera: Orientation

        /// The point whose cluster decides what the view through the portal sees (`pvsOrigin`).
        public var visibilityOrigin: Vector3

        /// A Boolean value that indicates whether the surface is a mirror rather than a window onto a camera.
        public var isMirror: Bool
    }

    /// Returns the first portal entity within reach of a surface's plane, the plane in the world, and the plane
    /// as the entity was matched against it.
    ///
    /// A surface on an entity has its plane turned into the world for its frame, and moved for matching.
    ///
    /// - Parameters:
    ///   - plane: The surface's plane in its own space (`R_PlaneForSurface`).
    ///   - entity: The entity the surface is drawn on, or `nil` for the world.
    ///   - viewOrigin: The viewer, for the entity's frame.
    ///   - entities: The scene's entities.
    /// - Returns: The matching entity and the plane in the world, or `nil` when no entity is close enough.
    static func match(
        plane: Plane, entity: RenderEntity?, viewOrigin: Vector3, entities: [RenderEntity]
    ) -> (entity: RenderEntity, plane: Plane)? {
        var original = plane
        var world = plane
        if let entity {
            let frame = Orientation(entity: entity, viewOrigin: viewOrigin)
            // R_LocalNormalToWorld, then each plane moved by the entity's origin.
            let axis = frame.axis
            let normal = Vector3(
                plane.normal.x * axis.forward.x + plane.normal.y * axis.left.x + plane.normal.z * axis.up.x,
                plane.normal.x * axis.forward.y + plane.normal.y * axis.left.y + plane.normal.z * axis.up.y,
                plane.normal.x * axis.forward.z + plane.normal.y * axis.left.z + plane.normal.z * axis.up.z)
            world = Plane(normal: normal, distance: plane.distance + normal.dot(frame.origin))
            original = Plane(normal: plane.normal, distance: plane.distance + plane.normal.dot(frame.origin))
        }
        for candidate in entities where candidate.type == ViewFrontEnd.portalKind {
            let distance = candidate.origin.dot(original.normal) - original.distance
            if distance > matchingDistance || distance < -matchingDistance { continue }
            return (candidate, world)
        }
        return nil
    }

    /// Returns a portal surface's frames, or `nil` when no portal entity is near its plane
    /// (`R_GetPortalOrientations`).
    ///
    /// - Parameters:
    ///   - plane: The surface's plane in its own space.
    ///   - entity: The entity the surface is drawn on, or `nil` for the world.
    ///   - viewOrigin: The viewer.
    ///   - entities: The scene's entities.
    ///   - time: The scene's time in milliseconds, for rotating cameras.
    /// - Returns: The portal.
    public static func orientations(
        plane: Plane, entity: RenderEntity?, viewOrigin: Vector3, entities: [RenderEntity], time: Int32
    ) -> Portal? {
        guard let (portal, plane) = match(plane: plane, entity: entity, viewOrigin: viewOrigin, entities: entities)
        else { return nil }
        let first = plane.normal
        let second = first.perpendicular
        let surfaceAxis = Axis(forward: first, left: second, up: first.cross(second))
        if portal.oldOrigin == portal.origin {
            let origin = plane.normal * plane.distance
            let cameraAxis = Axis(forward: Vector3.zero - first, left: second, up: surfaceAxis.up)
            return Portal(
                surface: Orientation(origin: origin, axis: surfaceAxis, viewOrigin: .zero),
                camera: Orientation(origin: origin, axis: cameraAxis, viewOrigin: .zero),
                visibilityOrigin: portal.oldOrigin, isMirror: true)
        }
        // The entity's origin moved onto the plane is the point the surface turns about.
        let distance = portal.origin.dot(plane.normal) - plane.distance
        let surfaceOrigin = portal.origin + first * -distance
        var cameraAxis = portal.axis
        cameraAxis.forward = Vector3.zero - cameraAxis.forward
        cameraAxis.left = Vector3.zero - cameraAxis.left
        if let degrees = rotation(of: portal, time: time) {
            cameraAxis.left = cameraAxis.left.rotated(about: cameraAxis.forward, degrees: degrees)
            cameraAxis.up = cameraAxis.forward.cross(cameraAxis.left)
        }
        return Portal(
            surface: Orientation(origin: surfaceOrigin, axis: surfaceAxis, viewOrigin: .zero),
            camera: Orientation(origin: portal.oldOrigin, axis: cameraAxis, viewOrigin: .zero),
            visibilityOrigin: portal.oldOrigin, isMirror: false)
    }

    /// Returns how far a portal's camera turns about its view, or `nil` when it doesn't.
    ///
    /// An entity with an old frame rotates: steadily at `frame` degrees a second, or, with no speed, swaying
    /// four degrees either side of `skinNumber`. Without one, `skinNumber` is a fixed turn.
    ///
    /// - Parameters:
    ///   - portal: The portal entity.
    ///   - time: The scene's time in milliseconds.
    /// - Returns: The turn in degrees.
    static func rotation(of portal: RenderEntity, time: Int32) -> Float? {
        if portal.oldFrame != 0 {
            if portal.frame != 0 { return Float(time) / 1000 * Float(portal.frame) }
            let sway = Float(sin(Double(Float(time) * 0.003)))
            return Float(portal.skinNumber) + sway * 4
        }
        return portal.skinNumber != 0 ? Float(portal.skinNumber) : nil
    }

    /// Returns a point carried from the surface's frame to the camera's (`R_MirrorPoint`).
    ///
    /// - Parameters:
    ///   - point: The point in the world.
    ///   - surface: The surface's frame.
    ///   - camera: The camera's frame.
    /// - Returns: The point seen from the camera.
    public static func mirrorPoint(_ point: Vector3, surface: Orientation, camera: Orientation) -> Vector3 {
        mirrorVector(point - surface.origin, surface: surface, camera: camera) + camera.origin
    }

    /// Returns a direction carried from the surface's frame to the camera's (`R_MirrorVector`).
    ///
    /// - Parameters:
    ///   - vector: The direction.
    ///   - surface: The surface's frame.
    ///   - camera: The camera's frame.
    /// - Returns: The direction seen from the camera.
    public static func mirrorVector(_ vector: Vector3, surface: Orientation, camera: Orientation) -> Vector3 {
        let from = [surface.axis.forward, surface.axis.left, surface.axis.up]
        let to = [camera.axis.forward, camera.axis.left, camera.axis.up]
        var result = Vector3.zero
        for index in 0..<3 { result = result + to[index] * vector.dot(from[index]) }
        return result
    }

    /// Returns the parameters of the view through a portal: the viewer carried through it, the plane that cuts
    /// away what lies behind the camera, and where it sees from (`R_MirrorViewBySurface`).
    ///
    /// - Parameters:
    ///   - portal: The portal.
    ///   - parameters: The view that sees the portal.
    /// - Returns: The portal view's parameters, its frustum made from its new origin and axes.
    public static func view(through portal: Portal, from parameters: ViewParameters) -> ViewParameters {
        let axis = parameters.axis
        var made = ViewParameters(
            origin: mirrorPoint(parameters.origin, surface: portal.surface, camera: portal.camera),
            axis: Axis(
                forward: mirrorVector(axis.forward, surface: portal.surface, camera: portal.camera),
                left: mirrorVector(axis.left, surface: portal.surface, camera: portal.camera),
                up: mirrorVector(axis.up, surface: portal.surface, camera: portal.camera)),
            fieldOfView: parameters.fieldOfView, viewport: parameters.viewport)
        made.isPortal = true
        made.isMirror = portal.isMirror
        made.visibilityOrigin = portal.visibilityOrigin
        let normal = Vector3.zero - portal.camera.axis.forward
        made.portalPlane = Plane(normal: normal, distance: portal.camera.origin.dot(normal))
        return made
    }
}
