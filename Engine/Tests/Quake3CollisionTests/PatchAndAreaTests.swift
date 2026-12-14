// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@testable import Quake3Collision

/// Tests of curved surfaces at their limits (T4.2).
@Suite("Patch collision")
struct PatchColliderTests {
    /// Returns the control points of a patch, in rows.
    ///
    /// - Parameters:
    ///   - width: The number of points in a row.
    ///   - height: The number of rows.
    ///   - position: Returns a point's position from its column and row.
    /// - Returns: The points.
    private func points(
        _ width: Int, _ height: Int, _ position: (Float, Float) -> Vector3
    ) -> [Vector3] {
        (0..<height).flatMap { row in (0..<width).map { position(Float($0), Float(row)) } }
    }

    @Test("A flat patch is one facet for each curve it is made of", arguments: [(3, 1), (5, 2), (7, 3)])
    func flatPatch(width: Int, facetCount: Int) throws {
        let flat = points(width, 3) { Vector3($0 * 32, $1 * 32, 8) }
        let collider = try PatchCollider(width: width, height: 3, points: flat)
        #expect(collider.facets.count == facetCount)
        for facet in collider.facets {
            #expect(abs(collider.planes[facet.surfacePlane].normal.z) == 1)
            // The last border is the facet's back.
            let back = try #require(collider.borders[facet.borders].last)
            #expect(back == PatchBorder(planeIndex: facet.surfacePlane, isInward: true))
        }
    }

    @Test("A patch that is a point or a line has nothing to hit")
    func degeneratePatches() throws {
        let point = points(3, 3) { _, _ in Vector3(1, 2, 3) }
        #expect(try PatchCollider(width: 3, height: 3, points: point).facets.isEmpty)
        let line = points(3, 3) { column, _ in Vector3(column * 16, 0, 0) }
        #expect(try PatchCollider(width: 3, height: 3, points: line).facets.isEmpty)
    }

    @Test("Sizes that aren't a patch's are errors", arguments: [(1, 3), (3, 2), (4, 3), (131, 3)])
    func badSizes(width: Int, height: Int) {
        let flat = points(width, height) { Vector3($0, $1, 0) }
        #expect(throws: EngineError.self) { try PatchCollider(width: width, height: height, points: flat) }
    }

    @Test("A curve that needs more columns than the grid has is an error")
    func tooLargeGrid() {
        let huge = points(31, 3) { column, row in
            Vector3(column * 4096, row * 64, column.truncatingRemainder(dividingBy: 2) * 60000)
        }
        #expect(throws: EngineError.drop("CM_GeneratePatchFacets: grid is > MAX_GRID_SIZE")) {
            try PatchCollider(width: 31, height: 3, points: huge)
        }
    }

    @Test("A surface that needs too many planes is an error")
    func tooManyPlanes() {
        // No two pieces are parallel, so nearly every one adds planes.
        let crumpled = points(21, 21) { column, row in
            let mixed = column * column * 7 + row * row * 13 + column * row * 3
            return Vector3(column * 64, row * 64, mixed.truncatingRemainder(dividingBy: 17) * 9)
        }
        #expect(throws: EngineError.drop("MAX_PATCH_PLANES")) {
            try PatchCollider(width: 21, height: 21, points: crumpled)
        }
    }

    @Test("A surface that needs too many facets is an error")
    func tooManyFacets() {
        // A flat sheet whose points bunch up is cut finely, and its facets share their planes.
        let bunched = points(21, 21) { column, row in
            Vector3(((column + 1) / 2).rounded(.down) * 256, ((row + 1) / 2).rounded(.down) * 256, 0)
        }
        #expect(throws: EngineError.drop("MAX_FACETS")) {
            try PatchCollider(width: 21, height: 21, points: bunched)
        }
    }
}

/// Tests of which areas are connected through open doors (T4.5).
@Suite("Area connections")
struct AreaConnectionsTests {
    @Test("An area is connected to itself only, until a portal opens")
    func closedPortals() throws {
        var areas = AreaConnections(areaCount: 3)
        #expect(areas.areConnected(1, 1))
        #expect(!areas.areConnected(0, 1))
        try areas.adjustPortal(between: 0, and: 1, isOpen: true)
        #expect(areas.areConnected(0, 1) && areas.areConnected(1, 0))
        #expect(!areas.areConnected(0, 2))
    }

    @Test("Connections go through other areas and end when any portal between closes")
    func chains() throws {
        var areas = AreaConnections(areaCount: 4)
        for area in 0..<3 { try areas.adjustPortal(between: area, and: area + 1, isOpen: true) }
        #expect(areas.areConnected(0, 3))
        try areas.adjustPortal(between: 1, and: 2, isOpen: false)
        #expect(!areas.areConnected(0, 3))
        #expect(areas.areConnected(2, 3))
    }

    @Test("Two doors between the same areas must both close")
    func countsDoors() throws {
        var areas = AreaConnections(areaCount: 2)
        try areas.adjustPortal(between: 0, and: 1, isOpen: true)
        try areas.adjustPortal(between: 1, and: 0, isOpen: true)
        try areas.adjustPortal(between: 0, and: 1, isOpen: false)
        #expect(areas.areConnected(0, 1))
        try areas.adjustPortal(between: 0, and: 1, isOpen: false)
        #expect(!areas.areConnected(0, 1))
    }

    @Test("Bits are added to those already there")
    func bitsAccumulate() throws {
        var areas = AreaConnections(areaCount: 10)
        try areas.adjustPortal(between: 0, and: 9, isOpen: true)
        var bits = [UInt8](repeating: 0, count: areas.byteCount)
        areas.insertBits(ofAreasConnectedTo: 0, into: &bits)
        areas.insertBits(ofAreasConnectedTo: 4, into: &bits)
        #expect(bits == [0b0001_0001, 0b0000_0010])
    }

    @Test("A refused change leaves the connections as they were")
    func refusedChange() throws {
        var areas = AreaConnections(areaCount: 2)
        let before = areas
        #expect(throws: EngineError.self) { try areas.adjustPortal(between: 0, and: 1, isOpen: false) }
        #expect(throws: EngineError.self) { try areas.adjustPortal(between: 0, and: 2, isOpen: true) }
        #expect(areas == before)
        #expect(!areas.areConnected(0, 2))
    }
}
