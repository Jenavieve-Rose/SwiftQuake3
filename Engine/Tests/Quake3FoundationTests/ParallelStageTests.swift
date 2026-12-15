// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

/// Tests of the parallel stage that the engine's parallel work is built on (D-11).
@Suite("Parallel stage")
struct ParallelStageTests {
    @Test("A stage gives its results in the inputs' order, serially and in parallel")
    func stageKeepsOrder() async {
        let inputs = Array(0..<500)
        let serial = await ParallelStage.map(inputs, isParallel: false) { $0 * $0 }
        let parallel = await ParallelStage.map(inputs, isParallel: true) { $0 * $0 }
        #expect(serial == inputs.map { $0 * $0 })
        #expect(parallel == serial)
    }

    @Test("A stage with no input or one gives the same in both modes")
    func smallInputs() async {
        #expect(await ParallelStage.map([Int](), isParallel: true) { $0 }.isEmpty)
        #expect(await ParallelStage.map([7], isParallel: true) { $0 + 1 } == [8])
    }

    @Test("The synchronous stage gives its results in the inputs' order, serially and in parallel")
    func synchronousStageKeepsOrder() {
        let inputs = Array(0..<500)
        let serial = ParallelStage.mapNow(inputs, isParallel: false) { $0 * 3 }
        let parallel = ParallelStage.mapNow(inputs, isParallel: true) { $0 * 3 }
        #expect(serial == inputs.map { $0 * 3 })
        #expect(parallel == serial)
        #expect(ParallelStage.mapNow([Int](), isParallel: true) { $0 }.isEmpty)
    }

    @Test("Ranges cover every element once, in order, each of the given size but the last")
    func rangesCoverCount() {
        #expect(ParallelStage.ranges(count: 10, size: 4) == [0..<4, 4..<8, 8..<10])
        #expect(ParallelStage.ranges(count: 8, size: 4) == [0..<4, 4..<8])
        #expect(ParallelStage.ranges(count: 0).isEmpty)
        #expect(ParallelStage.ranges(count: 3, size: 0) == [0..<1, 1..<2, 2..<3])
    }
}
