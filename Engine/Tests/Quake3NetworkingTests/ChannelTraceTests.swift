// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Runs a capture of id's `net_chan.c`, `cl_net_chan.c`, `sv_net_chan.c` and the packets outside connections through
/// the port (T6.4 to T6.6).
@Suite("Channels and packets against id's code", .tags(.parity))
struct ChannelTraceTests {
    @Test("Packets have id's bytes, and loss, repeats and changed order end as with id")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "network.txt")
        // The steps of the lobby use some of the same verbs for other things.
        let end = try #require(trace.steps.firstIndex { $0.verb == "lobby" })
        let steps = trace.steps[..<end].filter { ChannelReplay.verbs.contains($0.verb) }
        var replay = ChannelReplay()
        for step in steps { #expect(try replay.run(step) == step.rows, "\(step)") }
        #expect(replay.datagrams.count > 290)
    }

    @Test("Addresses are read and shown as id does")
    func matchesReferenceAddresses() throws {
        let steps = try ReferenceTrace(named: "network.txt").steps.filter { $0.verb == "address" }
        try #require(!steps.isEmpty)
        for step in steps {
            let text = NetworkAddress(step.field(0)).map(\.description) ?? "none"
            #expect([["address", text]] == step.rows, "\(step)")
        }
    }

    @Test("Every packet outside a connection reads and writes back to id's bytes")
    func matchesReferencePackets() throws {
        let trace = try ReferenceTrace(named: "network.txt")
        let start = try #require(trace.steps.firstIndex { $0.verb == "lobby" })
        var count = 0
        for step in trace.steps[start...] {
            for row in step.rows where row[0] == "packet" {
                let packet = [UInt8](hexadecimal: row[2])
                // The answer to `echo` is bare text that no end reads.
                if step.field(0).hasSuffix([UInt8]("echo hello".utf8).hexadecimal) { continue }
                let sender: ConnectionEnd = step.verb == "toserver" ? .server : .client
                #expect(PacketRebuild.packet(from: packet, sender: sender) == packet, "\(step)")
                count += 1
            }
        }
        #expect(count >= 15)
    }
}
