// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests with maps that are damaged or made to do harm, because a map can come from any server.
@Suite("Damaged maps in collision")
struct DamagedCollisionTests {
    /// Runs a few queries of every kind, for what they might do to the program and not for their results.
    ///
    /// - Parameter map: The map.
    private func exercise(_ map: CollisionMap) {
        var queries = CollisionQueries(map: map, seed: 7)
        var workspace = TraceWorkspace()
        var list = LeafList(limit: 16)
        for shape in TraceQuery.Shape.allCases {
            for _ in 0..<5 {
                _ = map.trace(queries.worldTrace(shape: shape), using: &workspace)
                guard map.modelCount > 1, let traces = try? queries.modelTraces(against: .submodel, shape: shape) else {
                    continue
                }
                for trace in traces { _ = map.trace(trace, using: &workspace) }
            }
        }
        map.findLeafs(touching: map.bounds(of: .world), into: &list)
        _ = map.canSee(0, from: 1)
        _ = map.contents(at: .zero)
    }

    @Test(
        "A map with any byte changed gives an error or a map that can be used",
        arguments: [0x00, 0x7F, 0xFF] as [UInt8])
    func changedBytes(value: UInt8) throws {
        let trace = try ReferenceTrace(named: "collision.txt")
        let step = try #require(trace.steps.first { $0.field(0).hasSuffix("maps/room.bsp") })
        let contents = Array(step.field(1).gameBytes.dropFirst())
        var usableCount = 0
        for position in stride(from: Int(value) % 7, to: contents.count, by: 97) {
            var damaged = contents
            damaged[position] = value
            guard let file = try? BSPFile(contents: damaged, file: "maps/damaged.bsp"),
                let map = try? CollisionMap(file)
            else { continue }
            usableCount += 1
            exercise(map)
        }
        #expect(usableCount > 50)
    }

    /// Returns a map whose tree is a chain of nodes, each with a leaf in front.
    ///
    /// - Parameter depth: The number of nodes.
    /// - Returns: The map.
    /// - Throws: The decoder's error.
    private func chain(depth: Int) throws -> BSPFile {
        var builder = BSPBuilder()
        builder.lumps[3] = BSPBuilder.numbers(
            (1...depth).flatMap { [6, -1, $0 < depth ? Int32($0) : -2, -64, -64, 0, 64, 64, 128] })
        return try BSPFile(contents: builder.contents, file: "maps/chain.bsp")
    }

    @Test("A tree that is far deeper than any real one can be followed on a task's small stack")
    func deepTree() async throws {
        let map = try CollisionMap(chain(depth: 50000))
        await Task.detached { exercise(map) }.value
    }

    @Test("Leafs that all list everything take no more memory than the file")
    func overlappingLists() throws {
        // 20,000 leafs that each list the same 20,000 brushes would be 400 million entries if each had its own.
        let count: Int32 = 20000
        var builder = BSPBuilder()
        builder.lumps[4] = BSPBuilder.numbers(
            (0..<count).flatMap { _ in [0, 0, 0, -64, 0, 64, 64, 128, 0, count, 0, count] })
        builder.lumps[5] = Data(count: Int(count) * 4)
        builder.lumps[6] = Data(count: Int(count) * 4)
        let clock = ContinuousClock()
        let file = try BSPFile(contents: builder.contents, file: "maps/lists.bsp")
        let time = try clock.measure { exercise(try CollisionMap(file)) }
        #expect(time < .seconds(5))
    }
}
