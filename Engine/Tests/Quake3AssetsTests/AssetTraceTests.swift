// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the traces of id's own decoders through the port (T3.3 to T3.6).
@Suite("Asset traces", .tags(.parity))
struct AssetTraceTests {
    @Test("Every step gives id's rows", arguments: ["assets-images", "assets-models", "assets-materials"])
    func matchesReference(name: String) throws {
        let trace = try ReferenceTrace(named: "\(name).txt")
        var replay = try AssetReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == AssetReplay.comparable(step), "\(step)") }
    }

    @Test("Every material of the scripts is what id's parser makes of it, messages included")
    func materialsMatchReference() throws {
        let trace = try ReferenceTrace(named: "assets-materials.txt")
        var replay = try AssetReplay(trace)
        for step in trace.steps where step.verb == "scripts" { _ = try replay.run(step) }
        let expected = AssetReplay.materialRows(of: try #require(trace.steps.first { $0.verb == "materials" }))
        let actual = replay.materialRows()
        #expect(expected.count > 50)
        #expect(actual.keys.sorted() == expected.keys.sorted())
        for (name, rows) in expected { #expect(actual[name] == rows, "\(name)") }
    }
}
