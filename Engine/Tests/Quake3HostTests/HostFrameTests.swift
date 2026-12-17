// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Commands
import Quake3Host
import Quake3TestSupport
import Testing

/// T13.1 and T13.6: the steps of a frame of local play, and a fault of a module mid-game.
@Suite("Host frames in local play", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct HostFrameTests {
    @Test("T13.1: each frame runs id's steps in Com_Frame's order")
    func stageOrder() async throws {
        let session = try await HostSession.start(commandLine: "+set g_doWarmup 0 +map q3dm1")
        try #require(await session.run(until: { $0.client.state == .active }, frames: 600))
        session.host.isRecordingStages = true
        _ = session.host.takeStages()
        session.post(.key(.upArrow, isDown: true))
        for _ in 0..<20 {
            await session.run(frames: 1)
            let stages = session.host.takeStages()
            try #require(stages.count == 10, "\(stages)")
            #expect(stages[0] == .events)
            #expect(Self.isPackets(stages[1], client: true) && Self.isPackets(stages[2], client: false))
            #expect(stages[3] == .commands)
            #expect(stages[4] == .serverFrame(16))
            #expect(stages[5] == .events)
            #expect(Self.isPackets(stages[6], client: true) && Self.isPackets(stages[7], client: false))
            #expect(stages[8] == .commands)
            #expect(stages[9] == .clientFrame(16))
        }
        session.post(.key(.upArrow, isDown: false))
        await session.run(frames: 1)
        _ = session.host.takeStages()
        session.post(.consoleLine("map_restart 0"))
        await session.run(frames: 1)
        let restart = session.host.takeStages()
        #expect(restart.contains(.serverCommand("map_restart")), "\(restart)")
        if let command = restart.firstIndex(of: .serverCommand("map_restart")),
            let frame = restart.firstIndex(where: { if case .serverFrame = $0 { true } else { false } })
        {
            #expect(command < frame)
        }
    }

    @Test("T13.6: a fault in the cgame mid-game returns to the menu with a message, and play starts again")
    func faultReturnsToMenu() async throws {
        // The fault is an instruction budget, which only bytecode has: the native cgame is the default since Q-6.
        let session = try await HostSession.start(commandLine: "+set vm_cgame 2 +set g_doWarmup 0 +map q3dm1")
        try #require(await session.run(until: { $0.client.state == .active }, frames: 600))
        await session.run(frames: 20)
        #expect(session.host.client.limitClientGameInstructions(to: 200_000))
        let dropped = await session.run(until: { $0.client.state == .disconnected }, frames: 120)
        // CL_Frame brings up the main menu in the frame after the drop.
        await session.run(frames: 2)
        let output = session.host.takeOutput()
        #expect(dropped, "\(output.suffix(2000))")
        #expect(output.contains("too many instructions"))
        #expect(session.host.client.variables.string("com_errorMessage").contains("too many instructions"))
        #expect(session.host.client.keyCatchers.contains(.userInterface))
        #expect(!session.host.isServerRunning)
        #expect(session.host.client.variables.integer("sv_running") == 0)
        #expect(session.host.fatalError == nil)

        session.post(.consoleLine("map q3dm1"))
        let again = await session.run(until: { $0.client.state == .active }, frames: 600)
        #expect(again, "\(session.host.takeOutput().suffix(2000))")
        #expect(session.host.fatalError == nil)
    }

    @Test("quit shuts the server and the client down, and lets the renderer and the sound system go (Com_Quit_f)")
    func quitShutsDown() async throws {
        let session = try await HostSession.start(commandLine: "+set g_doWarmup 0 +map q3dm1")
        try #require(await session.run(until: { $0.client.state == .active }, frames: 600))
        session.post(.consoleLine("quit"))
        await session.run(frames: 1)
        #expect(session.host.isQuitRequested)
        #expect(session.host.link.status.isQuitRequested)
        _ = session.recording.takeLines()
        await session.host.shutDown()
        let calls = session.recording.takeLines()
        #expect(calls.contains("shutdown\t1"))
        #expect(calls.contains("sound\tshutdown"), "\(calls)")
        #expect(!session.host.isServerRunning)
        #expect(session.host.client.variables.integer("sv_running") == 0)
        #expect(session.host.client.variables.integer("cl_running") == 0)
        #expect(session.host.takeOutput().contains("----- CL_Shutdown -----"))
    }

    /// Returns `true` if a step is the delivery of packets to the client or to the server; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - stage: The step.
    ///   - client: Whether the packets are the client's.
    /// - Returns: Whether the step is that delivery.
    static func isPackets(_ stage: HostStage, client: Bool) -> Bool {
        switch stage {
        case .clientPackets: client
        case .serverPackets: !client
        default: false
        }
    }
}
