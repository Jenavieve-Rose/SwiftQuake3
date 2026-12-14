// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Runs a capture of id's `msg.c` and `huffman.c` through the port (T6.1 to T6.3).
@Suite("Messages against id's code", .tags(.parity))
struct MessageTraceTests {
    @Test(
        "Numbers, text, commands, entities and players have id's bytes, and read back as id reads them",
        arguments: MessageReplay.verbs.sorted())
    func matchesReference(verb: String) throws {
        let steps = try ReferenceTrace(named: "network.txt").steps.filter { $0.verb == verb }
        try #require(!steps.isEmpty)
        for step in steps {
            // After `end` id's position says how far it read past the message, which the port doesn't.
            let expected = step.rows.map { $0.count == 3 && $0[1].hasSuffix("end") ? Array($0.dropLast()) : $0 }
            #expect(try MessageReplay.run(step) == expected, "\(step)")
        }
    }
}
