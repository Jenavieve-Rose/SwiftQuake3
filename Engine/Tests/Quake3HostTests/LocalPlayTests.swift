// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Commands
import Quake3Host
import Quake3TestSupport
import Testing

@Suite("Local play", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct LocalPlayTests {
    @Test("map q3dm1 from the command line brings the player into the game")
    func entersGame() async throws {
        let session = try await HostSession.start(commandLine: "+map q3dm1")
        let entered = await session.run(until: { $0.client.state == .active }, frames: 400)
        let output = session.host.takeOutput()
        #expect(entered, "\(output.suffix(3000))")
        #expect(session.host.isServerRunning)
        #expect(session.host.fatalError == nil)
    }
}
