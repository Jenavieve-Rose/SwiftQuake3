// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3TestSupport
import Quake3VM
import Testing

/// Runs the traces of id's own interpreter through the port's (T5.1, T5.2, T5.6 and T5.7).
@Suite("Virtual machine trace", .tags(.parity))
struct MachineTraceTests {
    @Test("Every instruction, and 10,000 random sequences, give id's results and memory")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "virtual-machine.txt")
        var replay = MachineReplay { try MadePrograms.contents(of: $0) }
        var sequenceCount = 0
        // The first steps load files that aren't there or aren't programs, which LoadingTests covers.
        let start = try #require(trace.steps.firstIndex { $0.verb == "vmload" && $0.field(0) == "operations" })
        for step in trace.steps[start...] where step.verb != "vminfo" {
            let rows = try replay.run(step)
            #expect(rows == step.rows.filter { $0.first != "print" }, "\(step)")
            if step.verb == "sequences" { sequenceCount += rows.count }
        }
        #expect(sequenceCount == 10000)
    }

    @Test(
        "The retail modules make id's system calls and leave id's memory", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func retailModulesMatchReference() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var replay = MachineReplay { name in try #require(try files.contents(of: "vm/\(name).qvm")) }
        for step in try ReferenceTrace(named: "retail-virtual-machine.txt").steps {
            #expect(try replay.run(step) == step.rows, "\(step)")
        }
    }
}
