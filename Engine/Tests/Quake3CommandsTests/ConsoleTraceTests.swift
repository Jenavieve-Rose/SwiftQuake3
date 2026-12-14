// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T1.2, T1.4 and T1.6: the console against traces of id's `cmd.c`, `cvar.c`, `cl_keys.c` and `common.c`.
///
/// Each trace is a script that id's code ran. The same steps run here, in one console for each trace, and
/// every row has to be the same: printed text, arguments, values, flags, counts and cursor positions.
@Suite("Console against id's code", .tags(.parity))
struct ConsoleTraceTests {
    @Test(
        "Every step gives id's rows",
        arguments: [
            ("command-buffer.txt", 80), ("cvars.txt", 120), ("cvar-limit.txt", 14), ("keys.txt", 60),
            ("edit-field.txt", 200),
        ]
    )
    func matchesReference(fixture: String, minimumSteps: Int) throws {
        let steps = try ReferenceTrace(named: fixture).steps
        #expect(steps.count >= minimumSteps)
        var console = ConsoleReplay()
        for step in steps {
            let rows = console.run(step)
            #expect(rows == step.rows, "\(step)")
        }
    }

    @Test("The tokenizer splits every line of command-tokens.tsv as the reference does")
    func tokensMatchReference() throws {
        let inputs = URL(filePath: #filePath).appending(path: "../../../../Reference/inputs/command-lines.txt")
        let lines = try Data(contentsOf: inputs.standardizedFileURL)
            .split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let rows = try ReferenceTrace.lines(ofFixture: "command-tokens.tsv").dropFirst()
        #expect(rows.count == 32 && lines.count == 32)
        for (line, row) in zip(lines, rows) {
            let arguments = CommandArguments(tokenizing: String(gameBytes: line))
            let expected = Array(ReferenceTrace.fields(of: row).dropFirst().prefix(2 + arguments.count))
            #expect(
                [String(arguments.count), arguments.joined(from: 1)] + arguments.tokens == expected, "\(row)")
        }
    }
}
