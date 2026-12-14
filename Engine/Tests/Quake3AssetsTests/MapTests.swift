// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests the decoding of a whole map made by hand (T3.1).
@Suite("Maps")
struct MapTests {
    /// The map of one room, decoded.
    private let map: BSPFile

    /// Decodes the map.
    ///
    /// - Throws: The decoder's error, which fails every test.
    init() throws { map = try BSPFile(contents: BSPBuilder().contents, file: "maps/room.bsp") }

    @Test("Surfaces of all four kinds keep their geometry, material, fog and light")
    func surfaces() throws {
        #expect(map.surfaces.map(\.kind) == [.planar, .patch(width: 3, height: 3), .triangleSoup, .flare])
        #expect(map.surfaces.map(\.vertices) == [0..<4, 4..<13, 0..<3, 0..<0])
        #expect(map.surfaces.map(\.indexes) == [0..<6, 0..<0, 6..<9, 0..<0])
        #expect(map.surfaces.map(\.lighting) == [.lightmap(0), .lightmap(1), .vertex, .dynamic])
        #expect(map.surfaces.map(\.fogIndex) == [nil, 0, nil, nil])
        #expect(map.surfaces.map(\.materialIndex) == [0, 0, 0, 2])
        #expect(map.surfaces[0].lightmapOrigin == Vector3(1, 2, 3))
        #expect(map.surfaces[0].lightmapVectors == [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)])
        #expect(map.indexes == [0, 1, 2, 2, 1, 3, 0, 1, 2])
        let corner = try #require(map.vertices.dropFirst(3).first)
        #expect(corner.position == Vector3(32, 32, 0))
        #expect(corner.textureCoordinates == SIMD2(1, 1))
        #expect(corner.lightmapCoordinates == SIMD2(0.5, 0.5))
        #expect(corner.normal == Vector3(0, 0, 1))
        #expect(corner.colour == SIMD4(3, 100, 200, 255))
    }

    @Test("The tree, brushes, planes, materials and fogs refer to each other as written")
    func structure() throws {
        #expect(map.nodes.map(\.front) == [.leaf(0)])
        #expect(map.nodes.map(\.back) == [.leaf(1)])
        #expect(map.planes[map.nodes[0].planeIndex] == Plane(normal: Vector3(1, 0, 0), distance: 0))
        #expect(map.nodes[0].bounds == Bounds(minimum: Vector3(-64, -64, 0), maximum: Vector3(64, 64, 128)))
        #expect(map.leafs.map(\.cluster) == [0, 1])
        #expect(map.leafs.map(\.surfaces) == [0..<2, 2..<4])
        #expect(map.leafs.map(\.brushes) == [0..<1, 0..<0])
        #expect(map.leafSurfaces == [0, 1, 2, 3])
        #expect(map.leafBrushes == [0])
        #expect(map.models.map(\.surfaces) == [0..<4])
        #expect(map.models.map(\.brushes) == [0..<1])
        #expect(map.brushes.map(\.sides) == [0..<6])
        #expect(map.brushSides.map(\.planeIndex) == [0, 1, 2, 3, 4, 5])
        #expect(map.materials.map(\.name) == ["test/wall", "test/fog", "test/flare"])
        #expect(map.materials[0].surfaceFlags == .noImpact)
        #expect(map.materials[1].contents == .fog)
        let fog = try #require(map.fogs.first)
        #expect(fog.materialName == "test/fog")
        #expect(fog.visibleSide == 5)
    }

    @Test("Visibility is a bit for each pair of clusters, and everything is seen from outside")
    func visibility() {
        #expect(map.visibility.clusterCount == 2)
        #expect(map.visibility.canSee(0, from: 0))
        #expect(!map.visibility.canSee(1, from: 0))
        #expect(map.visibility.canSee(0, from: 1))
        #expect(map.visibility.canSee(1, from: 1))
        #expect(map.visibility.canSee(1, from: -1))
        #expect(!map.visibility.canSee(-1, from: 0))
    }

    @Test("A row of visibility goes on into its next byte")
    func wideVisibility() throws {
        var builder = BSPBuilder()
        // Ten clusters. The first sees only the eighth and the ninth, counted from zero.
        builder.lumps[16] = BSPBuilder.numbers([10, 2])
        builder.lumps[16].append(contentsOf: [0, 0b11] + [UInt8](repeating: 0, count: 18))
        let visibility = try BSPFile(contents: builder.contents, file: "maps/room.bsp").visibility
        #expect((0..<10).filter { visibility.canSee($0, from: 0) } == [8, 9])
    }

    @Test("Entities are found by key whatever its case")
    func entities() throws {
        #expect(map.entities.count == 3)
        #expect(map.entities[0]["message"] == "One room")
        #expect(map.entities[1]["origin"] == "0 0 24")
        #expect(map.entities[2]["noise"] == "sound/hum")
        #expect(map.entities[2]["none"] == nil)
    }

    @Test("Lightmaps and the light grid keep their bytes")
    func light() throws {
        #expect(map.lightmaps.map { $0.pixels.first } == [50, 60])
        #expect(map.lightmaps.allSatisfy { $0.pixels.count == 128 * 128 * 3 })
        let grid = try #require(map.lightGrid)
        #expect(grid.size == SIMD3(3, 3, 2))
        #expect(grid.origin == Vector3(-64, -64, 0))
        #expect(grid.samples.count == 144)
    }

    @Test("A grid of the wrong size is left out, as id does")
    func wrongLightGrid() throws {
        var builder = BSPBuilder()
        builder.lumps[15].removeLast(8)
        #expect(try BSPFile(contents: builder.contents, file: "maps/room.bsp").lightGrid == nil)
    }

    @Test("A map without visibility shows every cluster")
    func withoutVisibility() throws {
        var builder = BSPBuilder()
        builder.lumps[16].removeAll()
        let map = try BSPFile(contents: builder.contents, file: "maps/room.bsp")
        #expect(map.visibility.canSee(1, from: 0))
    }

    @Test("The parallel decoder gives the same map")
    func parallel() async throws {
        let parallel = try await BSPFile.decodingInParallel(contents: BSPBuilder().contents, file: "maps/room.bsp")
        #expect(parallel == map)
    }
}
