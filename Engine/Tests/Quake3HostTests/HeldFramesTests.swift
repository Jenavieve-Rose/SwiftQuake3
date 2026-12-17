// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Host
import Quake3TestSupport
import Testing

/// The host's run loop while the app holds its frames, as it does at launch until the window is in full screen and
/// whenever the window changes mode.
@Suite("Held frames", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct HeldFramesTests {
    @Test("A started host says so before its first frame, runs none while held, and runs once let go")
    func heldFramesWait() async throws {
        let session = try await HostSession.start(commandLine: "")
        let link = session.host.link
        #expect(link.status.isStarted)
        #expect(link.status.frameCount == 0)
        link.holdFrames(true)
        let host = session.host
        let running = Task { @ClientActor in await host.run() }
        for _ in 0..<20 {
            session.advanceClock(by: 16)
            link.tick()
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(link.status.frameCount == 0)
        link.holdFrames(false)
        // A first frame can take seconds while other suites load maps alongside, so the wait is generous; it ends
        // as soon as a frame has run.
        for _ in 0..<3_000 where link.status.frameCount == 0 {
            session.advanceClock(by: 16)
            link.tick()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(link.status.frameCount > 0)
        link.finish()
        await running.value
        #expect(link.status.isStopped)
    }
}
