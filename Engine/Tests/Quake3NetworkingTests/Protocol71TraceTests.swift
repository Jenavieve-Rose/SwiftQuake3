// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Compares what 1.32b doesn't have with a capture of today's servers and clients (T6.8): the checksums and
/// connection packets of protocol 71, and IPv6 addresses.
@Suite("Protocol 71 and IPv6 against the reference", .tags(.parity))
struct Protocol71TraceTests {
    /// The steps of the capture.
    private let steps: [ReferenceTrace.Step]

    /// Reads the capture.
    ///
    /// - Throws: The file system's error when the fixture can't be read.
    init() throws {
        steps = try ReferenceTrace(named: "protocol-71.txt").steps
    }

    @Test("Packets with checksums are the same, and one with a wrong checksum is thrown away")
    func matchesReferenceChannels() throws {
        var channels: [Int: NetworkChannel] = [:]
        var packets: [[UInt8]] = []
        var wrongChecksumCount = 0
        for step in steps.prefix(while: { $0.verb != "lobby" }) {
            let slot = step.number(0)
            var rows: [[String]] = []
            switch step.verb {
            case "channel":
                channels[slot] = NetworkChannel(
                    end: slot & 1 == 1 ? .server : .client, port: UInt16(truncatingIfNeeded: step.number(1)),
                    checksumKey: Int32(truncatingIfNeeded: step.number(2)))
            case "sequences":
                channels[slot]?.outgoingSequence = Int32(truncatingIfNeeded: step.number(1))
                channels[slot]?.incomingSequence = Int32(truncatingIfNeeded: step.number(2))
            case "send", "sendmore":
                let body = [UInt8](patternOf: step.number(1), seed: step.number(2))
                let packet =
                    step.verb == "send" ? try channels[slot]?.transmit(body) : channels[slot]?.transmitNextFragment()
                let bytes = try #require(packet).bytes
                rows = [["packet", "\(packets.count)", bytes.hexadecimal]]
                packets.append(bytes)
            default:
                var packet = packets[step.number(1)]
                if step.number(2) >= 0 { packet[step.number(2)] ^= 1 }
                let result = channels[slot]?.receive(packet)
                let arrival = try #require(result)
                if arrival.outcome == .refused(.wrongChecksum) { wrongChecksumCount += 1 }
                rows = [["received", "nothing"]]
                if case .message(let body) = arrival.outcome, let sequence = channels[slot]?.incomingSequence {
                    rows = [["received", "\(body.count)", "\(sequence)", "\(arrival.droppedCount)", body.hexadecimal]]
                }
            }
            #expect(rows == step.rows, "\(step)")
        }
        #expect(wrongChecksumCount > 10)
    }

    @Test("Packets outside a connection read and write back to the same bytes")
    func matchesReferencePackets() throws {
        var count = 0
        for step in steps where ["ask", "toserver"].contains(step.verb) {
            let sender: ConnectionEnd = step.verb == "ask" ? .client : .server
            for row in step.rows where row[0] == "packet" {
                let packet = [UInt8](hexadecimal: row[2])
                #expect(PacketRebuild.packet(from: packet, sender: sender) == packet, "\(step)")
                count += 1
            }
        }
        #expect(count >= 16)
    }

    @Test("A connection's messages are ended but not scrambled")
    func matchesReferenceMessages() throws {
        var channel: ClientChannel?
        var port: UInt16 = 0
        for step in steps {
            switch step.verb {
            case "lobby":
                port = UInt16(truncatingIfNeeded: step.number(0))
                channel = ClientChannel(version: .version71, port: port, challenge: -1234)
            case "clientsend":
                var message = MessageWriter()
                message.write(bytes: [UInt8](patternOf: step.number(0), seed: step.number(1)))
                let packet = try channel?.transmit(message)
                #expect(packet?.bytes.hexadecimal == step.rows.first?.last, "\(step)")
            default: break
            }
        }
        #expect(port != 0)
    }

    @Test("Addresses of both families are read and shown as the reference does")
    func matchesReferenceAddresses() throws {
        let addresses = steps.filter { $0.verb == "address" }
        try #require(!addresses.isEmpty)
        for step in addresses {
            let row = NetworkAddress(step.field(0)).map { [$0.description, $0.hostDescription] } ?? ["none"]
            #expect([["address"] + row] == step.rows, "\(step)")
        }
    }
}
