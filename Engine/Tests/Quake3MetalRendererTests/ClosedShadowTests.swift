// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// T14F.8: the repaired volume shadows of `cg_shadows 5` (doc D-23).
///
/// Sarge's legs stand on `q3dm1`'s floors that have another surface below them. Each scene is drawn with the legs
/// casting and again marked `RF_NOSHADOW`; the difference is the shadow. It must darken the floor under the legs
/// by id's 0.6 and nothing else, and stay when the camera is inside the volume, which id's counting gets wrong;
/// the frames must come out the same with `com_parallel` 0 and 1. The volume's length is checked as geometry:
/// the renderer culls a model out of view, as id does, so no camera in the room below draws the legs' volume.
/// id's own stencil shadows at `cg_shadows 2` keep their test in `ShadowTests`.
@Suite(
    "Repaired volume shadows", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct ClosedShadowTests {
    /// The fields of view of the scenes, horizontal and vertical, in degrees.
    static let fieldOfView = SIMD2<Float>(90, 73.74)

    @Test("The shadow only darkens, by id's 0.6, and darkens the floor under the legs")
    func darkensTheFloor() throws {
        let probe = try Self.probe()
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        let spots = try Self.spots(probe)
        try #require(spots.count >= 3)
        for spot in spots.prefix(3) {
            let (shadowed, plain) = try Self.drawBoth(
                probe, view: ModelShadowTests.view(above: spot), model: model, spot: spot)
            let darker = try Self.compare(shadowed, plain, spot: spot)
            #expect(darker > 100, "spot \(spot): only \(darker) pixels darkened")
        }
    }

    @Test("The volume ends just past the floor and never reaches the room below")
    func endsAtTheFloor() throws {
        let probe = try Self.probe()
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        let mesh = try #require(probe.scene.models.mesh(model)).finest
        let casters = try #require(probe.scene.planner?.modelShadowWorld)
        let margin = FramePlanner.closedShadowMargin
        var checked = 0
        for spot in try Self.spots(probe) where checked < 4 {
            let (entity, towardLight) = try Self.placeLegs(probe, model: model, spot: spot)
            let points = Self.worldPoints(mesh, entity: entity)
            let lengths = try #require(
                casters.volumeLengths(
                    of: points, towardLight: towardLight, within: FramePlanner.shadowLength, margin: margin,
                    minimum: FramePlanner.closedShadowMinimum))
            var below = 0
            for (point, length) in zip(points, lengths) where point.z > spot.z + 0.5 {
                // The floor is level, at the spot's height; the margin past its plane along the light.
                let toFloor = (point.z - spot.z) / towardLight.z
                let expected = min(
                    max((point.z - spot.z + margin) / towardLight.z, FramePlanner.closedShadowMinimum),
                    FramePlanner.shadowLength)
                #expect(abs(length - expected) <= 0.01, "spot \(spot): \(length) against \(expected)")
                // Along the light from each point, past the floor: the ceiling of a room below.
                let crossings = ModelShadowTests.hits(along: -towardLight, from: point, in: casters)
                if let ceiling = crossings.first(where: { $0 > toFloor + 0.5 }) {
                    #expect(length < ceiling, "spot \(spot): the volume reaches the room below")
                    below += 1
                }
            }
            #expect(below > 0, "spot \(spot): nothing below the floor along the light")
            checked += 1
        }
        #expect(checked == 4)
    }

    @Test("The floor stays shadowed with the camera inside the volume")
    func cameraInsideTheVolume() throws {
        let probe = try Self.probe()
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        let mesh = try #require(probe.scene.models.mesh(model)).finest
        var checked = 0
        for spot in try Self.spots(probe).prefix(3) {
            let (entity, towardLight) = try Self.placeLegs(probe, model: model, spot: spot)
            let eye = try #require(Self.pointBehind(mesh, entity: entity, towardLight: towardLight))
            // Just behind the legs, inside their volume, looking down it at the floor.
            let angles = Angles(direction: -towardLight)
            let view = WorldViewCapture.View(
                name: "inside", origin: eye, angles: Vector3(angles.pitch, angles.yaw, angles.roll), pixels: [])
            let (shadowed, plain) = try Self.drawBoth(probe, view: view, model: model, spot: spot)
            let width = Int(probe.surface.size.width)
            let centre = (Int(probe.surface.size.height) / 2 * width + width / 2) * 4
            for channel in 0..<3 {
                let lit = Float(plain[centre + channel])
                let dark = Float(shadowed[centre + channel])
                #expect(abs(dark - lit * 0.6) <= 2, "spot \(spot): centre \(dark) against \(lit)")
            }
            _ = try Self.compare(shadowed, plain, spot: spot)
            checked += 1
        }
        #expect(checked == 3)
    }

    /// Returns the legs' points at frame 0, in world units.
    ///
    /// - Parameters:
    ///   - mesh: The legs' finest level.
    ///   - entity: The legs.
    /// - Returns: Every surface's points, placed by the entity's origin and axis.
    static func worldPoints(_ mesh: MD3Model, entity: RenderEntity) -> [Vector3] {
        mesh.surfaces.flatMap { surface in
            surface.vertices.prefix(surface.vertexCount).map { vertex in
                let local = vertex.position
                return entity.origin + entity.axis.forward * local.x + entity.axis.left * local.y
                    + entity.axis.up * local.z
            }
        }
    }

    /// Returns a point just behind the largest triangle of the legs that faces away from the light.
    ///
    /// The point is 3 units from the triangle's centre along the light's way, so it is inside the triangle's
    /// shadow volume: the floor straight ahead of it, away from the light, is in the triangle's shadow.
    ///
    /// - Parameters:
    ///   - mesh: The legs' finest level.
    ///   - entity: The legs, at frame 0.
    ///   - towardLight: The unit direction toward the light, in world space.
    /// - Returns: The point in world units, or `nil` when no triangle faces well away from the light.
    static func pointBehind(_ mesh: MD3Model, entity: RenderEntity, towardLight: Vector3) -> Vector3? {
        var best: (area: Float, centre: Vector3)?
        for surface in mesh.surfaces {
            let corners = surface.vertices.prefix(surface.vertexCount).map { vertex in
                let local = vertex.position
                return entity.origin + entity.axis.forward * local.x + entity.axis.left * local.y
                    + entity.axis.up * local.z
            }
            for first in stride(from: 0, to: surface.indexes.count / 3 * 3, by: 3) {
                let a = corners[Int(surface.indexes[first])]
                let b = corners[Int(surface.indexes[first + 1])]
                let c = corners[Int(surface.indexes[first + 2])]
                let normal = simd_cross(b - a, c - a)
                let area = simd_length(normal) / 2
                guard area > 0, simd_dot(normal / (2 * area), towardLight) < -0.5,
                    area > best?.area ?? 0
                else { continue }
                best = (area, (a + b + c) / 3)
            }
        }
        return best.map { $0.centre - towardLight * 3 }
    }

    @Test("com_parallel 0 and 1 draw the same frame at cg_shadows 5")
    func parallelMatches() throws {
        let probe = try Self.probe()
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        for spot in try Self.spots(probe).prefix(3) {
            let entities = [ModelShadowTests.legs(model: model, standingOn: spot)]
            var frames: [[UInt8]] = []
            for isParallel in [false, true] {
                probe.scene.worldSettings.isParallel = isParallel
                frames.append(
                    try probe.draw(
                        ModelShadowTests.view(above: spot), fieldOfView: Self.fieldOfView, time: 10_000,
                        entities: entities))
            }
            #expect(frames[0] == frames[1], "spot \(spot)")
        }
        probe.scene.worldSettings.isParallel = false
    }

    /// Returns a 320×240 probe with `q3dm1` loaded at `cg_shadows 5`.
    ///
    /// - Returns: The probe, its planner holding the world's casters.
    /// - Throws: Whatever setting up the GPU, the files or the map throws.
    static func probe() throws -> WorldViewProbe {
        let probe = try WorldViewProbe(map: ModelShadowTests.map, width: 320, height: 240)
        probe.scene.worldSettings.shadows = 5
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld(ModelShadowTests.map)
        probe.scene.endRegistration()
        if let error = probe.scene.takeError() { throw error }
        return probe
    }

    /// Returns floors of the world with another surface below them (``ModelShadowTests/stackedFloors(in:)``).
    ///
    /// - Parameter probe: A probe loaded at `cg_shadows 5`.
    /// - Returns: The floors, in world units, in the casters' order.
    /// - Throws: An error when the probe has no casters.
    static func spots(_ probe: WorldViewProbe) throws -> [Vector3] {
        ModelShadowTests.stackedFloors(in: try #require(probe.scene.planner?.modelShadowWorld))
    }

    /// Draws the legs standing on a floor once and returns them with the direction toward their light.
    ///
    /// - Parameters:
    ///   - probe: The probe.
    ///   - model: The handle of `lower.md3`.
    ///   - spot: The floor the legs stand on.
    /// - Returns: The legs and the unit direction toward the light the grid gave them, in world space.
    /// - Throws: An error the renderer kept from the frame, or when the legs got no light.
    static func placeLegs(_ probe: WorldViewProbe, model: Int32, spot: Vector3) throws
        -> (entity: RenderEntity, towardLight: Vector3)
    {
        let entity = ModelShadowTests.legs(model: model, standingOn: spot)
        _ = try probe.draw(
            ModelShadowTests.view(above: spot), fieldOfView: fieldOfView, time: 10_000, entities: [entity])
        let light = try #require(probe.scene.frontEnd.entityLights.first ?? nil).direction
        let axis = entity.axis
        return (entity, simd_normalize(axis.forward * light.x + axis.left * light.y + axis.up * light.z))
    }

    /// Draws a scene with the legs casting and again with them marked `RF_NOSHADOW`.
    ///
    /// - Parameters:
    ///   - probe: The probe.
    ///   - view: The viewpoint.
    ///   - model: The handle of `lower.md3`.
    ///   - spot: The floor the legs stand on.
    /// - Returns: The two frames' pixels, the casting one first.
    /// - Throws: An error the renderer kept from a frame.
    static func drawBoth(_ probe: WorldViewProbe, view: WorldViewCapture.View, model: Int32, spot: Vector3) throws
        -> (shadowed: [UInt8], plain: [UInt8])
    {
        var entity = ModelShadowTests.legs(model: model, standingOn: spot)
        let shadowed = try probe.draw(view, fieldOfView: fieldOfView, time: 10_000, entities: [entity])
        entity.effects |= ModelShadowTests.noShadowFlag
        let plain = try probe.draw(view, fieldOfView: fieldOfView, time: 10_000, entities: [entity])
        return (shadowed, plain)
    }

    /// Checks that a shadowed frame differs from the plain one only by id's darkening, and counts the pixels it
    /// darkened.
    ///
    /// id's darkening multiplies the frame by 60 per cent grey (`RB_ShadowFinish`), so every pixel is either
    /// unchanged or 0.6 of itself, within rounding.
    ///
    /// - Parameters:
    ///   - shadowed: The frame with the legs casting.
    ///   - plain: The frame with them marked `RF_NOSHADOW`.
    ///   - spot: The floor, for the messages.
    /// - Returns: The number of pixels darkened.
    /// - Throws: Never; it records failed expectations.
    static func compare(_ shadowed: [UInt8], _ plain: [UInt8], spot: Vector3) throws -> Int {
        var darker = 0
        var wrong = 0
        for index in stride(from: 0, to: plain.count, by: 4) {
            let changed = (0..<3).contains { shadowed[index + $0] != plain[index + $0] }
            guard changed else { continue }
            let darkened = (0..<3).allSatisfy {
                abs(Float(shadowed[index + $0]) - Float(plain[index + $0]) * 0.6) <= 2
            }
            if darkened { darker += 1 } else { wrong += 1 }
        }
        #expect(wrong == 0, "spot \(spot): \(wrong) pixels changed otherwise than by id's darkening")
        return darker
    }
}
