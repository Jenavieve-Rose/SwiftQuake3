// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Runs the trace of id's portal maths through the port's ``PortalMaths`` (11.5).
///
/// The script, `Reference/id/scripts/assets-portal.script`, puts mirrors and cameras (still, turned, turning
/// and swaying) near seven planes, with one just too far away that matching must skip, and asks for the
/// portal from four views, on the world and on a moved and turned model. id's `R_GetPortalOrientations` writes
/// the surface's and camera's frames and where the portal sees from; the view carried through them by
/// `R_MirrorPoint` and `R_MirrorVector`, and its clipping plane, follow.
@Suite("Portal trace", .tags(.parity))
struct PortalTraceTests {
    @Test("Portal frames and the views through them are id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-portal.txt")
        var replay = PortalReplay()
        var portals = 0
        for step in trace.steps {
            let rows = replay.run(step)
            #expect(rows == MaterialReplay.comparable(step), "\(step)")
            if step.verb == "portal", rows.first?[1] != "none" { portals += 1 }
        }
        #expect(portals == 49)
    }
}

/// The port's portal maths, run by the steps of `assets-portal.txt` and written as the rows
/// `Reference/id/assets_portal.c` writes.
///
/// `portalentity` and `portalmodel` add an entity to the scene, `portalclear` empties it, `portalview` sets the
/// viewer and the time, and `portal` finds a surface's portal and writes it. Steps that set up files write
/// nothing.
///
/// ```swift
/// var replay = PortalReplay()
/// for step in trace.steps { #expect(replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct PortalReplay {
    /// The scene's entities, in the order the steps added them.
    private var entities: [RenderEntity] = []

    /// The viewer, as `portalview` set it.
    private var view = ViewParameters(
        origin: .zero, axis: .identity, fieldOfView: SIMD2(90, 90), viewport: SIMD4(0, 0, 640, 480))

    /// The scene's time in milliseconds.
    private var time: Int32 = 0

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        switch step.verb {
        case "portalclear":
            entities.removeAll()
        case "portalentity":
            var entity = RenderEntity()
            entity.type = ViewFrontEnd.portalKind
            entity.origin = Self.vector(step, 0)
            entity.oldOrigin = Self.vector(step, 3)
            entity.axis = Axis(forward: Self.vector(step, 6), left: Self.vector(step, 9), up: Self.vector(step, 12))
            entity.frame = Int32(step.number(15))
            entity.oldFrame = Int32(step.number(16))
            entity.skinNumber = Int32(step.number(17))
            entities.append(entity)
        case "portalmodel":
            var entity = RenderEntity()
            entity.origin = Self.vector(step, 0)
            entity.axis = Axis(forward: Self.vector(step, 3), left: Self.vector(step, 6), up: Self.vector(step, 9))
            entities.append(entity)
        case "portalview":
            view.origin = Self.vector(step, 0)
            view.axis = Axis(forward: Self.vector(step, 3), left: Self.vector(step, 6), up: Self.vector(step, 9))
            time = Int32(step.number(12))
        case "portal":
            return portal(step)
        default:
            break
        }
        return []
    }

    /// Returns the rows of a `portal` step: the frames, where the portal sees from, and the view through it.
    ///
    /// - Parameter step: The step: the plane's normal and distance, and the entity it is on or -1 for the world.
    /// - Returns: `portal none`, or `portal mirror|camera` and the rows that follow it.
    private func portal(_ step: ReferenceTrace.Step) -> [[String]] {
        let plane = Plane(normal: Self.vector(step, 0), distance: Self.float(step, 3))
        let index = step.number(4)
        let entity = index < 0 ? nil : entities[index]
        guard
            let portal = PortalMaths.orientations(
                plane: plane, entity: entity, viewOrigin: view.origin, entities: entities, time: time)
        else { return [["portal", "none"]] }
        let through = PortalMaths.view(through: portal, from: view)
        let clip = through.portalPlane ?? Plane(normal: .zero, distance: 0)
        func frame(_ label: String, _ orientation: Orientation) -> [[String]] {
            [orientation.origin, orientation.axis.forward, orientation.axis.left, orientation.axis.up].map {
                Self.row(label, $0)
            }
        }
        return [["portal", portal.isMirror ? "mirror" : "camera"]] + frame("surface", portal.surface)
            + frame("camera", portal.camera) + [Self.row("pvs", portal.visibilityOrigin)]
            + [through.origin, through.axis.forward, through.axis.left, through.axis.up, clip.normal].map {
                Self.row("view", $0)
            } + [["view", SkyReplay.bits(clip.distance)]]
    }

    /// Returns a row of a vector's three components as id's bit patterns.
    ///
    /// - Parameters:
    ///   - label: The row's label.
    ///   - vector: The vector.
    /// - Returns: The row.
    private static func row(_ label: String, _ vector: Vector3) -> [String] {
        [label, [vector.x, vector.y, vector.z].map(SkyReplay.bits).joined(separator: " ")]
    }

    /// Returns a step's field read as id's `strtof` reads it.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - index: The field's position.
    /// - Returns: The number, or 0 when the field isn't one.
    private static func float(_ step: ReferenceTrace.Step, _ index: Int) -> Float {
        Float(step.field(index)) ?? 0
    }

    /// Returns three of a step's fields as a vector.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - first: The position of the first component.
    /// - Returns: The vector.
    private static func vector(_ step: ReferenceTrace.Step, _ first: Int) -> Vector3 {
        Vector3(float(step, first), float(step, first + 1), float(step, first + 2))
    }
}
