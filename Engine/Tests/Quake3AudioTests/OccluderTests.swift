// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3Audio

/// T12.7: the walls that block sound, from a synthetic two-room map and from `q3dm1`.
@Suite("T12.7: occluder geometry")
struct OccluderTests {
    /// A box brush of the synthetic map, with its contents and model.
    struct Box {
        /// The smallest corner.
        let minimum: Vector3

        /// The largest corner.
        let maximum: Vector3

        /// The material, by number: 0 solid, 1 fog, 3 water, 4 trigger, 5 player clip, 6 solid detail.
        var material = 0

        /// A seventh, slanted side cutting the box, if any.
        var slant: Plane?
    }

    /// The world's solid brushes, in order: a floor, a ceiling, four outer walls, a doorway's wall and a slanted
    /// block.
    ///
    /// Together they make two rooms joined by a doorway.
    static let solidBoxes: [Box] = [
        Box(minimum: Vector3(-272, -144, -16), maximum: Vector3(272, 144, 0)),
        Box(minimum: Vector3(-272, -144, 128), maximum: Vector3(272, 144, 144)),
        Box(minimum: Vector3(-272, -144, 0), maximum: Vector3(-256, 144, 128)),
        Box(minimum: Vector3(256, -144, 0), maximum: Vector3(272, 144, 128)),
        Box(minimum: Vector3(-256, -144, 0), maximum: Vector3(256, -128, 128)),
        Box(minimum: Vector3(-256, 128, 0), maximum: Vector3(256, 144, 128)),
        Box(minimum: Vector3(-8, -128, 0), maximum: Vector3(8, -32, 128)),
        Box(minimum: Vector3(-8, 32, 0), maximum: Vector3(8, 128, 128), material: 6),
        Box(minimum: Vector3(-8, -32, 96), maximum: Vector3(8, 32, 128)),
        Box(
            minimum: Vector3(-200, 50, 0), maximum: Vector3(-150, 100, 64),
            slant: Plane(normal: simd_normalize(Vector3(1, 1, 0)), distance: Float(-70 * 0.5.squareRoot()))),
    ]

    /// The world's brushes that are not solid: fog, water, a trigger and a player clip.
    static let otherBoxes: [Box] = [
        Box(minimum: Vector3(100, -100, 0), maximum: Vector3(200, 0, 64), material: 1),
        Box(minimum: Vector3(-200, -100, 0), maximum: Vector3(-100, 0, 32), material: 3),
        Box(minimum: Vector3(100, 20, 0), maximum: Vector3(150, 100, 64), material: 4),
        Box(minimum: Vector3(-250, -120, 0), maximum: Vector3(-220, -90, 128), material: 5),
    ]

    /// The door, a solid brush of the map's second model, which moves and so doesn't block.
    static let door = Box(minimum: Vector3(-8, -32, 0), maximum: Vector3(8, 32, 96))

    /// Returns a box's side planes in q3map's order: −x, +x, −y, +y, −z, +z, then any slant.
    ///
    /// - Parameter box: The box.
    /// - Returns: The planes, facing out.
    static func planes(of box: Box) -> [Plane] {
        var planes: [Plane] = []
        for axis in 0..<3 {
            var normal = Vector3.zero
            normal[axis] = -1
            planes.append(Plane(normal: normal, distance: -box.minimum[axis]))
            normal[axis] = 1
            planes.append(Plane(normal: normal, distance: box.maximum[axis]))
        }
        if let slant = box.slant { planes.append(slant) }
        return planes
    }

    /// Returns the synthetic two-room map, made from the builder's room with new materials, planes and brushes.
    ///
    /// - Returns: The map.
    /// - Throws: The decoder's error if the file is malformed.
    static func twoRooms() throws -> BSPFile {
        var builder = BSPBuilder()
        var planes = ByteBuilder()
        var brushes = ByteBuilder()
        var sides = ByteBuilder()
        // The builder's seven planes stay first: its nodes use the last.
        let base: [(Vector3, Float)] = [
            (Vector3(-1, 0, 0), 64), (Vector3(1, 0, 0), 64), (Vector3(0, -1, 0), 64), (Vector3(0, 1, 0), 64),
            (Vector3(0, 0, -1), 0), (Vector3(0, 0, 1), 128), (Vector3(1, 0, 0), 0),
        ]
        var planeCount = 0
        for (normal, distance) in base {
            for number in [normal.x, normal.y, normal.z, distance] { planes.append(number) }
            planeCount += 1
        }
        var sideCount = 0
        for box in solidBoxes + otherBoxes + [door] {
            let boxPlanes = Self.planes(of: box)
            for number in [Int32(sideCount), Int32(boxPlanes.count), Int32(box.material)] { brushes.append(number) }
            for plane in boxPlanes {
                for number in [plane.normal.x, plane.normal.y, plane.normal.z, plane.distance] { planes.append(number) }
                for number in [Int32(planeCount), Int32(box.material)] { sides.append(number) }
                planeCount += 1
                sideCount += 1
            }
        }
        builder.lumps[1] = Self.materialsLump()
        builder.lumps[2] = planes.data
        builder.lumps[7] = Self.modelsLump()
        builder.lumps[8] = brushes.data
        builder.lumps[9] = sides.data
        return try BSPFile(contents: builder.contents, file: "maps/tworooms.bsp")
    }

    /// Returns the two rooms' materials lump: a wall, then a material of each kind of content that is not a wall.
    ///
    /// - Returns: The lump's bytes: for each material, its name in 64 bytes, its surface flags and its contents.
    static func materialsLump() -> Data {
        var materials = ByteBuilder()
        let kinds: [(String, Int)] = [
            ("test/wall", 1), ("test/fog", 0x40), ("test/flare", 0), ("test/water", 0x20),
            ("test/trigger", 0x4000_0000), ("test/clip", 0x1_0000), ("test/detail", 0x800_0001),
        ]
        for (name, contents) in kinds {
            materials.append(text: name, paddedTo: 64)
            materials.append(UInt32(0))
            materials.append(UInt32(contents))
        }
        return materials.data
    }

    /// Returns the two rooms' models lump: the world, with every box but the door, then the door as a model of its
    /// own.
    ///
    /// - Returns: The lump's bytes: for each model, its bounds, its first surface and count, and its first brush
    ///   and count.
    static func modelsLump() -> Data {
        var models = ByteBuilder()
        let worldCount = Int32(solidBoxes.count + otherBoxes.count)
        for (first, count, surfaces) in [(Int32(0), worldCount, Int32(4)), (worldCount, Int32(1), Int32(0))] {
            for number in [-272, -144, -16, 272, 144, 144] as [Float] { models.append(number) }
            for number in [0, surfaces, first, count] { models.append(number) }
        }
        return models.data
    }

    /// Checks that each mesh is closed and has its brush's bounds, as `CM_BoundBrush` takes them.
    ///
    /// - Parameters:
    ///   - geometry: The meshes.
    ///   - file: The map they came from.
    static func expectClosedWithBounds(_ geometry: OccluderGeometry, of file: BSPFile) {
        for mesh in geometry.meshes {
            let sides = file.brushes[mesh.brush].sides.map { file.planes[file.brushSides[$0].planeIndex] }
            guard let expected = OccluderGeometry.axialBounds(of: sides) else {
                Issue.record("brush \(mesh.brush) has fewer than six sides")
                continue
            }
            #expect(mesh.isClosed, "brush \(mesh.brush) is open")
            let bounds = mesh.bounds
            let error = max(
                simd_reduce_max(simd_abs(bounds.minimum - expected.minimum)),
                simd_reduce_max(simd_abs(bounds.maximum - expected.maximum)))
            #expect(error < 0.05, "brush \(mesh.brush): \(bounds) against \(expected)")
        }
    }

    @Test("Two rooms: every solid world brush is a closed mesh with its bounds; water, triggers, clips and doors none")
    func twoRoomMap() throws {
        let file = try Self.twoRooms()
        let geometry = OccluderGeometry(file: file)
        #expect(geometry.meshes.map(\.brush) == Array(Self.solidBoxes.indices))
        Self.expectClosedWithBounds(geometry, of: file)
        let slanted = try #require(geometry.meshes.last)
        #expect(slanted.triangles.count == 7 * 2 * 3 + 2 * 3, "a box with one corner cut has seven faces")
    }

    @Test("A mesh with a missing face is not closed")
    func openMeshIsCaught() throws {
        var mesh = try #require(OccluderGeometry(brushes: [Self.planes(of: Self.door)]).meshes.first)
        #expect(mesh.isClosed)
        mesh.triangles.removeLast(3)
        #expect(!mesh.isClosed)
    }

    @Test(
        "q3dm1: every solid world brush is a closed mesh with its bounds", .tags(.retailData),
        .enabled(if: RetailData.isAvailable, "Needs the retail data"))
    func q3dm1() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let file = try BSPFile(contents: try #require(try files.contents(of: "maps/q3dm1.bsp")), file: "maps/q3dm1.bsp")
        let clock = ContinuousClock()
        var geometry = OccluderGeometry(brushes: [])
        let time = clock.measure { geometry = OccluderGeometry(file: file) }
        let solid = (file.models[0].brushes).filter {
            file.materials[file.brushes[$0].materialIndex].contents.contains(.solid)
        }
        #expect(geometry.meshes.map(\.brush) == solid)
        Self.expectClosedWithBounds(geometry, of: file)
        print(
            "q3dm1: \(geometry.meshes.count) walls, \(geometry.meshes.map(\.triangles.count).reduce(0, +) / 3) triangles in \(time)"
        )
    }

    @Test(
        "No walls survive a map change: a new map replaces them and leaving the map removes them", .tags(.audioDevice))
    func mapChange() throws {
        let output = try PHASEAudioOutput()
        defer { output.shutdown() }
        var frame = PHASESmokeTests.emptyFrame()
        frame.worldChange = .load(OccluderGeometry(file: try Self.twoRooms()))
        output.play(frame)
        #expect(output.hasWorld && output.isOccluding)
        frame.worldChange = .load(OccluderGeometry(brushes: [Self.planes(of: Self.door)]))
        output.play(frame)
        #expect(output.hasWorld && output.isOccluding)
        frame.worldChange = .unload
        output.play(frame)
        #expect(!output.hasWorld && !output.isOccluding)
    }
}
