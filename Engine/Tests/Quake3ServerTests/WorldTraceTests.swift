// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Runs the trace of id's own server world through the port (T7.1 and T7.2).
@Suite("Server world trace", .tags(.parity))
struct WorldTraceTests {
    @Test("Every step gives id's rows, to the last bit", arguments: ["maps/room.bsp", "maps/halls.bsp"])
    func matchesReference(path: String) throws {
        let trace = try ReferenceTrace(named: "world.txt")
        let start = try #require(trace.steps.firstIndex { $0.verb == "loadmap" && $0.field(0) == path })
        // The first step after the map clears the world, as a new replay does.
        let steps = trace.steps[(start + 2)...].prefix { $0.verb != "loadmap" }
        #expect(steps.count == 42)
        var assembler = QVMAssembler()
        assembler.uninitializedSize = 0x100000
        assembler.add(3, 8)
        assembler.add(4, 8)
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        var replay = WorldReplay(
            map: try CollisionMap(TestMaps.file(path, in: trace)),
            machine: VirtualMachine(program: program, name: "test", handler: SilentHost()))
        for step in steps {
            let rows = try replay.run(step)
            #expect(rows.count == step.rows.count, "\(step)")
            let difference = zip(rows, step.rows).enumerated().first { $0.element.0 != $0.element.1 }
            #expect(
                difference == nil,
                "\(step), row \(difference?.offset ?? 0): \(difference?.element.0 ?? []), not \(difference?.element.1 ?? [])"
            )
        }
    }
}
