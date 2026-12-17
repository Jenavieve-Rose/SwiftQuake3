// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// T14F.6 and T14F.7: shadow-mapped model shadows under `cg_shadows 4` (doc D-22).
///
/// The projection is checked against its definition; on `q3dm1` a player's legs stand on floors that have another
/// surface below them, the maps are read back, and the receiving rule is applied to the first and second surface
/// along the shadow's light: the first is darkened, the second is not. The frames themselves are compared with the
/// same scene drawn with the legs marked `RF_NOSHADOW`, and with `com_parallel` 0 and 1.
@Suite(
    "Model shadow maps", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct ModelShadowTests {
    /// The map the scenes are drawn on.
    static let map = "maps/q3dm1.bsp"

    /// The world units the receiving rule keeps a point lit when a world surface is that much nearer the light,
    /// as `modelShadowWorldBias` in `Shaders/ModelShadow.metal`.
    static let worldBias: Float = 2

    /// The world units the models' depth is moved towards the light before it is compared, as
    /// `modelShadowCasterBias` in `Shaders/ModelShadow.metal`.
    static let casterBias: Float = 1

    /// The `RF_NOSHADOW` render flag (`tr_types.h`).
    static let noShadowFlag: Int32 = 64

    @Test("The map spans the models' sphere across and runs from its lit side to the reach past it")
    func projection() {
        var generator = SeededGenerator(seed: 22)
        for _ in 0..<200 {
            // The light grid's directions are unit length.
            let light = simd_normalize(
                Vector3(
                    Float.random(in: -1...1, using: &generator), Float.random(in: -1...1, using: &generator),
                    Float.random(in: -1...1, using: &generator)))
            let centre = Vector3(
                Float.random(in: -2000...2000, using: &generator), Float.random(in: -2000...2000, using: &generator),
                Float.random(in: -500...500, using: &generator))
            let radius = Float.random(in: 8...60, using: &generator)
            let shadow = ModelShadow(centre: centre, radius: radius, lightDirection: light)
            #expect(abs(simd_length(shadow.direction) - 1) < 1e-5)
            #expect(shadow.direction.z >= 0.5 / Float(1.25).squareRoot() - 1e-6)
            func place(_ point: Vector3) -> Vector3 {
                let clip = shadow.mapFromWorld * SIMD4(point, 1)
                return Vector3(clip.x, clip.y, clip.z)
            }
            let lit = place(centre + shadow.direction * shadow.radius)
            #expect(abs(lit.x) < 1e-3 && abs(lit.y) < 1e-3 && abs(lit.z) < 1e-4)
            let reach = place(centre - shadow.direction * (shadow.radius + ModelShadow.reach))
            #expect(abs(reach.z - 1) < 1e-4)
            let across = simd_normalize(simd_cross(shadow.direction, Vector3(0.3, -0.7, 0.2)))
            let edge = place(centre + across * shadow.radius)
            #expect(abs(simd_length(SIMD2(edge.x, edge.y)) - 1) < 1e-4)
            #expect(abs(edge.z - shadow.radius / shadow.depthLength) < 1e-4)
            let below = centre - shadow.direction * (shadow.radius + ModelShadow.reach)
            #expect(shadow.mayReach(Bounds(minimum: below - Vector3(repeating: 1), maximum: below)))
            let beyond = centre + Vector3(repeating: 2 * shadow.boxRadius + ModelShadow.reach)
            #expect(!shadow.mayReach(Bounds(minimum: beyond, maximum: beyond + Vector3(repeating: 8))))
        }
        #expect(simd_distance(ModelShadow.castDirection(Vector3(1, 0, 0)), simd_normalize(Vector3(1, 0, 0.5))) < 1e-6)
        #expect(ModelShadow.castDirection(Vector3(0, 0, 0)) == Vector3(0, 0, 1))
        #expect(ModelShadow.castDirection(Vector3(0, 0.6, 0.8)) == Vector3(0, 0.6, 0.8))
    }

    @Test("On q3dm1 the legs shadow the first surface along their light, never a surface behind it")
    func shadowsOnlyTheFirstSurface() throws {
        let probe = try Self.probe()
        let casters = try #require(probe.scene.planner?.modelShadowWorld)
        let maps = try #require(probe.scene.encoder.modelShadowMaps)
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        var checked = 0
        for spot in Self.stackedFloors(in: casters).prefix(60) {
            let entity = Self.legs(model: model, standingOn: spot)
            _ = try probe.draw(Self.view(above: spot), fieldOfView: SIMD2(90, 73.74), time: 10_000, entities: [entity])
            let frame = try #require(probe.scene.planner?.frame)
            try #require(frame.modelShadows.count == 1)
            let shadow = frame.modelShadows[0].shadow
            let hits = Self.hits(along: -shadow.direction, from: shadow.centre, in: casters)
            guard let first = hits.first, let second = hits.dropFirst().first(where: { $0 > first + 16 }) else {
                continue
            }
            let depths = try ShadowReadback.depths(of: maps.maps, renderer: probe.scene.renderer)
            let near = shadow.centre - shadow.direction * first
            let far = shadow.centre - shadow.direction * second
            guard Self.place(far, in: shadow).z < 0.95 else { continue }
            let firstCover = Self.cover(at: near, shadow: shadow, depths: depths)
            let secondCover = Self.cover(at: far, shadow: shadow, depths: depths)
            #expect(firstCover.models, "spot \(spot): the legs aren't in their map over the floor")
            #expect(firstCover.reaches, "spot \(spot): the floor itself hides the floor")
            #expect(!secondCover.reaches, "spot \(spot): the surface \(second - first) units behind is shadowed")
            checked += 1
            if checked == 4 { break }
        }
        #expect(checked == 4, "only \(checked) spots with a surface behind the floor")
    }

    @Test("The shadow only darkens, beside the legs, by at most id's 0.4; other pixels are untouched")
    func darkensTheFrame() throws {
        let probe = try Self.probe()
        let casters = try #require(probe.scene.planner?.modelShadowWorld)
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        let spot = try #require(Self.stackedFloors(in: casters).first)
        var entity = Self.legs(model: model, standingOn: spot)
        let view = Self.view(above: spot)
        let shadowed = try probe.draw(view, fieldOfView: SIMD2(90, 73.74), time: 10_000, entities: [entity])
        entity.effects |= Self.noShadowFlag
        let plain = try probe.draw(view, fieldOfView: SIMD2(90, 73.74), time: 10_000, entities: [entity])
        #expect(probe.scene.planner?.frame.modelShadows.isEmpty == true)
        var darker = 0
        for index in stride(from: 0, to: plain.count, by: 4) {
            for channel in 0..<3 {
                let lit = Float(plain[index + channel])
                let dark = Float(shadowed[index + channel])
                #expect(dark <= lit + 1, "pixel \(index / 4) is brighter in shadow")
                #expect(dark >= lit * 0.6 - 2, "pixel \(index / 4) is darker than a full shadow")
            }
            if Int(shadowed[index]) + 3 < Int(plain[index]) { darker += 1 }
        }
        #expect(darker > 100, "only \(darker) pixels darkened")
    }

    @Test("com_parallel 0 and 1 draw the same frame at cg_shadows 4")
    func parallelMatches() throws {
        let probe = try Self.probe()
        let casters = try #require(probe.scene.planner?.modelShadowWorld)
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        let spots = Array(Self.stackedFloors(in: casters).prefix(3))
        try #require(spots.count == 3)
        for spot in spots {
            let entities = [Self.legs(model: model, standingOn: spot)]
            var frames: [[UInt8]] = []
            for isParallel in [false, true] {
                probe.scene.worldSettings.isParallel = isParallel
                frames.append(
                    try probe.draw(
                        Self.view(above: spot), fieldOfView: SIMD2(90, 73.74), time: 10_000,
                        entities: entities))
                #expect(probe.scene.planner?.frame.modelShadows.count == 1)
            }
            #expect(frames[0] == frames[1], "spot \(spot)")
        }
        probe.scene.worldSettings.isParallel = false
    }

    /// Returns a 320×240 probe with `q3dm1` loaded at `cg_shadows 4`.
    ///
    /// - Returns: The probe, its world's model shadow maps made.
    /// - Throws: Whatever setting up the GPU, the files or the map throws.
    static func probe() throws -> WorldViewProbe {
        let probe = try WorldViewProbe(map: map, width: 320, height: 240)
        probe.scene.worldSettings.shadows = 4
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld(map)
        probe.scene.endRegistration()
        if let error = probe.scene.takeError() { throw error }
        return probe
    }

    /// Returns Sarge's legs standing on a floor, as a player's lower model is placed.
    ///
    /// - Parameters:
    ///   - model: The handle of `lower.md3`.
    ///   - spot: The point on the floor under the player, in world units.
    /// - Returns: The entity, its origin 24 units above the floor, as a player's.
    static func legs(model: Int32, standingOn spot: Vector3) -> RenderEntity {
        var entity = RenderEntity()
        entity.model = model
        entity.origin = spot + Vector3(0, 0, 24)
        entity.oldOrigin = entity.origin
        entity.lightingOrigin = entity.origin
        entity.axis = Axis(Angles(pitch: 0, yaw: 30, roll: 0))
        return entity
    }

    /// Returns a viewpoint above a spot looking down on it.
    ///
    /// - Parameter spot: The point on the floor, in world units.
    /// - Returns: The view, 70 units above the floor and 40 to the side, pitched down 60 degrees.
    static func view(above spot: Vector3) -> WorldViewCapture.View {
        WorldViewCapture.View(
            name: "model-shadow", origin: spot + Vector3(-40, 0, 70), angles: Vector3(60, 0, 0), pixels: [])
    }

    /// Returns floor points of the world with open space above them and another surface below them.
    ///
    /// A point is the centroid of a level, upward-facing triangle at least 48 units across, with nothing in the
    /// 96 units above it, and with another surface somewhere in the 200 units straight below it. Their order is
    /// the casters' own, so the same points come back each run.
    ///
    /// - Parameter casters: The world's casting surfaces.
    /// - Returns: The points, in world units.
    static func stackedFloors(in casters: ShadowCasters) -> [Vector3] {
        var spots: [Vector3] = []
        for first in stride(from: 0, to: casters.indices.count, by: 3) {
            let corners = (0..<3).map { index in
                let point = casters.points[Int(casters.indices[first + index])]
                return Vector3(point.x, point.y, point.z)
            }
            let normal = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            let area = simd_length(normal) / 2
            guard area > 48 * 48 / 2, abs(normal.z) > 0.999 * simd_length(normal) else { continue }
            let centroid = (corners[0] + corners[1] + corners[2]) / 3
            let above = hits(along: Vector3(0, 0, 1), from: centroid + Vector3(0, 0, 1), in: casters)
            guard above.allSatisfy({ $0 > 96 }) else { continue }
            let below = hits(along: Vector3(0, 0, -1), from: centroid + Vector3(0, 0, 1), in: casters)
            guard below.count >= 2, below[0] < 2, below[1] < 200, below[1] > 16 else { continue }
            spots.append(centroid)
        }
        return spots
    }

    /// Returns the distances along a ray at which it crosses the world's casting triangles, nearest first.
    ///
    /// Both sides of a triangle count (Möller–Trumbore).
    ///
    /// - Parameters:
    ///   - direction: The ray's unit direction.
    ///   - origin: Where it starts, in world units.
    ///   - casters: The world's casting surfaces.
    /// - Returns: The distances in world units, each above zero, sorted.
    static func hits(along direction: Vector3, from origin: Vector3, in casters: ShadowCasters) -> [Float] {
        var found: [Float] = []
        for surface in casters.surfaces where surface.isNear(origin, radius: 400) {
            for first in stride(from: surface.indices.lowerBound, to: surface.indices.upperBound, by: 3) {
                let corners = (0..<3).map { index in
                    let point = casters.points[Int(casters.indices[first + index])]
                    return Vector3(point.x, point.y, point.z)
                }
                let edge1 = corners[1] - corners[0]
                let edge2 = corners[2] - corners[0]
                let cross = simd_cross(direction, edge2)
                let determinant = simd_dot(edge1, cross)
                guard abs(determinant) > 1e-6 else { continue }
                let offset = origin - corners[0]
                let u = simd_dot(offset, cross) / determinant
                guard u >= 0, u <= 1 else { continue }
                let q = simd_cross(offset, edge1)
                let v = simd_dot(direction, q) / determinant
                guard v >= 0, u + v <= 1 else { continue }
                let distance = simd_dot(edge2, q) / determinant
                if distance > 0 && distance < 400 { found.append(distance) }
            }
        }
        return found.sorted()
    }

    /// Returns a point's place in a shadow's map.
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - shadow: The shadow.
    /// - Returns: x and y from -1 to 1 across the map, z its depth from 0 to 1.
    static func place(_ point: Vector3, in shadow: ModelShadow) -> Vector3 {
        let clip = shadow.mapFromWorld * SIMD4(point, 1)
        return Vector3(clip.x, clip.y, clip.z)
    }

    /// Returns what the receiving rule of `shadowCover` (`Shaders/ModelShadow.metal`) finds at a point of the
    /// frame's only shadow, read from its two layers without filtering.
    ///
    /// - Parameters:
    ///   - point: The point on a world surface, in world units.
    ///   - shadow: The frame's only shadow, in slot 0.
    ///   - depths: Every layer of the maps, read back.
    /// - Returns: `models`: the models are nearer the light than the point in its texel; `reaches`: no world
    ///   surface is nearer the light than the point, so a shadow may fall on it.
    static func cover(at point: Vector3, shadow: ModelShadow, depths: [Float]) -> (models: Bool, reaches: Bool) {
        let place = place(point, in: shadow)
        let size = ModelShadow.resolution
        let x = min(max(Int((place.x * 0.5 + 0.5) * Float(size)), 0), size - 1)
        let y = min(max(Int((0.5 - place.y * 0.5) * Float(size)), 0), size - 1)
        let models = depths[y * size + x]
        let world = depths[(size + y) * size + x]
        let length = shadow.depthLength
        return (models < place.z - casterBias / length, place.z <= world + worldBias / length)
    }
}
