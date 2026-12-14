// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests in a made-up room whose answers can be worked out by hand (T4.1).
///
/// The room goes from −512 to 512 in x and y and from 0 to 256 in z. `Reference/collision.py` describes the rest.
/// Things stop an eighth of a unit in front of what they hit.
@Suite("Collision room")
struct CollisionRoomTests {
    /// The room.
    private let map: CollisionMap

    /// The box a standing player takes up, in world units.
    private let player = Bounds(minimum: Vector3(-15, -15, -24), maximum: Vector3(15, 15, 32))

    /// Loads the room.
    ///
    /// - Throws: The decoder's error.
    init() throws {
        map = try CollisionMap(TestMaps.file("maps/room.bsp", in: ReferenceTrace(named: "collision.txt")))
    }

    /// Runs a trace with scratch memory of its own.
    ///
    /// - Parameter query: The trace.
    /// - Returns: The result.
    private func trace(_ query: TraceQuery) -> TraceResult {
        var workspace = TraceWorkspace()
        return map.trace(query, using: &workspace)
    }

    @Test("A point that falls stops just above the floor")
    func pointHitsFloor() throws {
        let result = trace(TraceQuery(start: Vector3(0, -100, 64), end: Vector3(0, -100, -64), mask: .solid))
        #expect(result.endPosition == Vector3(0, -100, 0.125))
        #expect(result.fraction == (64 - 0.125) / 128)
        #expect(result.plane == Plane(normal: Vector3(0, 0, 1), distance: 0))
        #expect(result.contents == .solid)
        #expect(!result.startsInSolid && !result.isAllSolid)
    }

    @Test("A player's box stops with its side, not its middle, at the wall", arguments: TraceQuery.Shape.allCases)
    func boxHitsWall(shape: TraceQuery.Shape) {
        let query = TraceQuery(
            start: Vector3(0, -100, 64), end: Vector3(0, -612, 64), box: player, shape: shape, mask: .solid,
            curves: [])
        let result = trace(query)
        #expect(result.endPosition == Vector3(0, -496.875, 64))
        #expect(result.plane?.normal == Vector3(0, 1, 0))
    }

    @Test("A trace that meets nothing ends where it was going")
    func openTrace() {
        let end = Vector3(30.1, -200.3, 200.7)
        let result = trace(TraceQuery(start: Vector3(0, -100, 200), end: end, mask: .solid))
        #expect(result == TraceResult(reaching: end))
    }

    @Test("Only what the mask names stops a trace")
    func mask() {
        let query = TraceQuery(start: Vector3(-384, 192, 200), end: Vector3(-384, 192, 10), mask: .solid)
        #expect(trace(query).fraction == 1)
        var player = query
        player.mask = [.solid, .playerClip]
        #expect(trace(player).endPosition.z == 128.125)
        #expect(trace(player).contents == .playerClip)
    }

    @Test("A box in a wall is in it all the way, and one that leaves a wall isn't")
    func solidStarts() {
        let inside = TraceQuery(start: Vector3(0, 0, -8), end: Vector3(4, 4, -8), mask: .solid)
        #expect(trace(inside).isAllSolid && trace(inside).startsInSolid)
        #expect(trace(inside).fraction == 0)
        let leaving = trace(TraceQuery(start: Vector3(0, -100, -8), end: Vector3(0, -100, 8), mask: .solid))
        #expect(leaving.startsInSolid && !leaving.isAllSolid)
        #expect(leaving.fraction == 1)
    }

    @Test("A trace that doesn't move is a test of the position")
    func positionTest() {
        let standing = TraceQuery(start: Vector3(0, -100, 24), end: Vector3(0, -100, 24), box: player, mask: .solid)
        // Touching counts here, as it does for id.
        #expect(trace(standing).isAllSolid)
        var above = standing
        above.start.z = 25
        above.end.z = 25
        #expect(!trace(above).startsInSolid)
        #expect(trace(above).fraction == 1)
    }

    @Test("Points tell what they are in")
    func contents() throws {
        #expect(map.contents(at: Vector3(0, -100, 64)) == [])
        #expect(map.contents(at: Vector3(0, -100, -8)) == .solid)
        #expect(map.contents(at: Vector3(300, -300, 20)) == .water)
        #expect(map.contents(at: Vector3(-384, 192, 64)) == .playerClip)
        let door = try map.model(at: 1)
        #expect(map.contents(at: Vector3(0, 0, 50), in: door) == .solid)
        let placement = ModelPlacement(origin: Vector3(100, 0, 0), angles: Angles(pitch: 0, yaw: 90, roll: 0))
        // Turned a quarter, the door is long in y instead of x.
        #expect(map.contents(at: Vector3(100, 30, 50), in: door, placement: placement) == .solid)
        #expect(map.contents(at: Vector3(130, 0, 50), in: door, placement: placement) == [])
    }

    @Test("A turned door gives the plane it has in the world")
    func turnedDoor() throws {
        let placement = ModelPlacement(origin: Vector3(100, 0, 0), angles: Angles(pitch: 0, yaw: 90, roll: 0))
        let query = TraceQuery(
            start: Vector3(0, 0, 50), end: Vector3(200, 0, 50), mask: .solid, model: try map.model(at: 1),
            placement: placement)
        let result = trace(query)
        // The door is 16 units thick, so its face is at x = 92.
        #expect(abs(result.endPosition.x - 91.875) < 0.001)
        let normal = try #require(result.plane?.normal)
        #expect(normal.distance(to: Vector3(-1, 0, 0)) < 0.001)
    }

    @Test("A model that the map doesn't have is an error, not a trap", arguments: [-1, 4, 255])
    func missingModel(index: Int) {
        #expect(throws: EngineError.drop("CM_InlineModel: bad number")) { try map.model(at: index) }
    }

    @Test("A leaf list keeps counting past its limit")
    func leafListLimit() {
        var all = LeafList(limit: 1000)
        map.findLeafs(touching: map.bounds(of: .world), into: &all)
        var few = LeafList(limit: 3)
        map.findLeafs(touching: map.bounds(of: .world), into: &few)
        #expect(all.leafs.count == map.leafs.count)
        #expect(few.leafs == Array(all.leafs.prefix(3)))
        #expect(few.last == all.last)
    }

    @Test("Nothing sees a place outside every cluster")
    func outsideClusters() {
        #expect(map.canSee(0, from: 0))
        #expect(!map.canSee(-1, from: 0))
        #expect(!map.canSee(map.clusterCount, from: 0))
    }

    @Test("Traces at the same time, each with its own scratch memory, agree with one after the other")
    func concurrentTraces() async {
        let map = map
        let run: @Sendable (Int) -> [TraceResult] = { seed in
            var queries = CollisionQueries(map: map, seed: seed)
            var workspace = TraceWorkspace()
            return (0..<200).map { index in
                map.trace(queries.worldTrace(shape: index % 2 == 0 ? .box : .capsule), using: &workspace)
            }
        }
        let parallel = await withTaskGroup(of: (Int, [TraceResult]).self) { group in
            for seed in 0..<16 { group.addTask { (seed, run(seed)) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        for seed in 0..<16 { #expect(parallel[seed] == run(seed)) }
    }
}
