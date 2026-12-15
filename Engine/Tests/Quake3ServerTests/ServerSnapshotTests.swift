// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Server

/// Tests of the snapshots the server sends against id's server (7.5).
@Suite("Server snapshots", .tags(.parity))
struct ServerSnapshotTests {
    @Test(
        "A loopback player on q3dm1 gets id's snapshots, byte for byte, for 200 server frames",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailSnapshotsMatchReference() async throws {
        // The capture loses 37 of the server's packets, so later snapshots change older ones or are sent whole.
        let labels = try await ServerClientTests.replayRetail("retail-snapshots.txt")
        #expect(labels["toclient"] == 166)
        #expect(labels["lost"] == 37)
    }

    @Test("A client away from the loopback waits for its rate and its time between snapshots")
    func rateHoldsSnapshotsBack() throws {
        let harness = try BridgeHarness(workspace: TemporaryWorkspace())
        let bridge = harness.bridge
        bridge.time = 1000
        let away = NetworkAddress.ipv4(SIMD4(192, 0, 2, 7), port: 27960)
        var message = MessageWriter()
        message.write(bytes: [UInt8](repeating: 0x5A, count: 200))
        let size = Int32(message.count)
        // (size + 48 bytes of headers) * 1000 / rate, against `snaps`: SV_RateMsec and SV_SendMessageToClient.
        let cases: [(address: NetworkAddress, connection: ClientConnection, rate: Int32, between: Int32, next: Int32)] =
            [
                (away, .active, 1000, 100, 1000 + size + 48),
                (away, .active, 25000, 50, 1050),
                (away, .primed, 25000, 50, 2000),
                (.loopback, .active, 1000, 100, 999),
            ]
        for (client, entry) in cases.enumerated() {
            bridge.clients[client] = ServerClient(address: entry.address, port: 1, challenge: 0)
            bridge.clients[client].connection = entry.connection
            bridge.clients[client].rate = entry.rate
            bridge.clients[client].snapshotMsec = entry.between
            bridge.sendMessage(message, to: client)
            #expect(bridge.clients[client].nextSnapshotTime == entry.next, "\(entry)")
        }
        #expect(bridge.clients[0].isRateDelayed)
        #expect(!bridge.clients[1].isRateDelayed)
    }
}
