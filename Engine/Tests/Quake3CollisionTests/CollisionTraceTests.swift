// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Runs the trace of id's own collision code through the port (T4.1, T4.2, T4.4 and T4.5).
@Suite("Collision trace", .tags(.parity))
struct CollisionTraceTests {
    @Test("Every step gives id's rows, to the last bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "collision.txt")
        var replay = CollisionReplay { path in try TestMaps.file(path, in: trace) }
        for step in trace.steps where !["loose", "pak", "mount"].contains(step.verb) {
            let rows = try replay.run(step)
            let expected = step.rows
            #expect(rows.count == expected.count, "\(step)")
            let difference = zip(rows, expected).enumerated().first { $0.element.0 != $0.element.1 }
            #expect(
                difference == nil,
                "\(step), row \(difference?.offset ?? 0): \(difference?.element.0 ?? []), not \(difference?.element.1 ?? [])"
            )
        }
    }
}
