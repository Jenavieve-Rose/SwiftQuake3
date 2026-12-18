// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3Server
import Quake3VM

extension GameHost {
    /// Runs frames until the ticks end, the player quits, or a fatal error stops the engine.
    ///
    /// With `r_swapInterval` set, a frame runs on each of the link's ticks, which the display link sends at each
    /// refresh. Without it the loop doesn't wait for ticks: it tries a frame again and again, as id's `Com_Frame`
    /// loop did, so the frame rate is limited only by `com_maxfps` (owner's call, 17 December 2026). Under a limit
    /// it sleeps until the next start of its ``FrameSchedule``, which spaces frames exactly `1/com_maxfps` seconds
    /// apart where id's millisecond clock rounded the interval down; between tries that are still too soon for the
    /// millisecond clock it sleeps a fifth of a millisecond. While the app holds the frames
    /// (``HostLink/holdFrames(_:)``), the loop waits for ticks and runs none.
    ///
    /// A quit then shuts the server and the client down (``shutDown()``). The console's text goes to standard
    /// output after each frame, and the last status published says the host stopped.
    ///
    /// ```swift
    /// Task { @ClientActor in await host.run() }
    /// ```
    public func run() async {
        var ticks = link.ticks.makeAsyncIterator()
        var schedule = FrameSchedule()
        while !link.isFinished {
            let isWaitingForTicks = isSynchronizedToDisplay || link.areFramesHeld
            if isWaitingForTicks {
                guard await ticks.next() != nil else { break }
            }
            if link.areFramesHeld { continue }
            let interval = isWaitingForTicks ? nil : FramePacing(variables: client.variables).frameInterval
            if let start = schedule.start(now: .now, interval: interval) {
                try? await Task.sleep(until: start, tolerance: Self.scheduleTolerance, clock: .continuous)
            }
            let attempt = ContinuousClock.now
            let hasRun = await runFrame(at: link.milliseconds())
            if hasRun { schedule.frameRan(now: attempt) }
            writeOutput()
            if isQuitRequested || fatalError != nil { break }
            if !isWaitingForTicks, !hasRun { try? await Task.sleep(for: Self.untimedRetryDelay) }
        }
        if isQuitRequested { await shutDown() }
        writeOutput()
        var status = link.status
        status.isStopped = true
        link.publish(status)
    }

    /// How long the loop sleeps after a try that was too soon for a frame, when frames don't wait for ticks.
    private static let untimedRetryDelay = Duration.microseconds(200)

    /// How late the system may wake the loop for a scheduled frame: a twentieth of a millisecond, small against
    /// the 4 to 17 ms between frames that `com_maxfps` 60 to 240 asks for.
    private static let scheduleTolerance = Duration.microseconds(50)

    /// Writes the console's text since the last call to standard output, as id's `Sys_Print` did on the Mac and
    /// Linux (`unix_main.c`), and forgets it.
    private func writeOutput() {
        let text = takeOutput()
        guard !text.isEmpty else { return }
        FileHandle.standardOutput.write(Data(text.utf8))
    }

    /// Runs one frame of the engine if it is time for one (`Com_Frame`, `common.c`).
    ///
    /// The configuration is saved if it changed, and system events and loopback packets are handled whether or not
    /// a frame runs, as id's loop handled them while it waited. A frame then runs the command buffer, the server's
    /// frame, the event loop and the command buffer again, and the client's frame. An error from any step is
    /// recovered from as `Com_Error` did, and ends the frame.
    ///
    /// ```swift
    /// try await host.runFrame(at: link.milliseconds())
    /// ```
    ///
    /// - Parameter now: The engine's clock, in milliseconds.
    /// - Returns: `true` if a frame ran; `false` if it was too soon or the engine has stopped.
    @discardableResult
    public func runFrame(at now: Int32) async -> Bool {
        guard fatalError == nil else { return false }
        var hasRun = false
        do {
            var shell = client
            shell.saveConfiguration(in: files)
            let pacing = FramePacing(variables: client.variables)
            try await runEventLoop()
            if let elapsed = clock.advance(to: now, pacing: pacing) {
                hasRun = true
                frameTime = now
                client.eventTime = now
                try await runCommands()
                let frame = FramePacing(variables: client.variables).gameTime(for: elapsed)
                if let warning = frame.warning { client.print(warning) }
                try await runServerFrame(milliseconds: frame.milliseconds)
                try await runEventLoop()
                try await runCommands()
                record(.clientFrame(frame.milliseconds))
                // The command the frame builds says how the mouse turns its view; without one it turns nothing.
                link.viewLatch.setRates(yaw: 0, pitch: 0)
                try client.runFrame(milliseconds: frame.milliseconds)
                sendClientPackets()
                frameCount += 1
            }
        } catch {
            await recover(from: error)
        }
        publishStatus()
        return hasRun
    }

    /// Hands the system events to the client, then the loopback packets to the client and to the server
    /// (`Com_EventLoop`).
    ///
    /// - Throws: `EngineError` when the client or the server fails on an event or a packet.
    func runEventLoop() async throws(EngineError) {
        for event in link.takeEvents() { events.post(event) }
        if let warning = events.takeWarning() { client.print(warning) }
        record(.events)
        while let event = events.next() { try handle(event) }
        var count = 0
        while let packet = loopback.receive(at: .client) {
            try client.receive(packet, from: .loopback)
            count += 1
        }
        record(.clientPackets(count))
        sendClientPackets()
        guard isServerRunning else {
            // Com_EventLoop drops the server's packets while no level runs.
            while loopback.receive(at: .server) != nil {}
            return
        }
        let turn = await server.receivePackets(variables: client.variables)
        record(.serverPackets(try absorb(turn)))
    }

    /// Hands one system event to the client (the cases of `Com_EventLoop`).
    ///
    /// - Parameter event: The event.
    /// - Throws: `EngineError` when a module fails on it.
    private func handle(_ event: SystemEvent) throws(EngineError) {
        switch event.kind {
        case .key(let key, let isDown): try client.keyEvent(key, isDown: isDown, time: UInt32(bitPattern: event.time))
        case .character(let character): try client.characterEvent(character)
        case .mouseMoved(let horizontal, let vertical): try client.mouseEvent(x: horizontal, y: vertical)
        case .joystickAxis(let axis, let value): try client.joystickEvent(axis: Int32(axis), value: value)
        case .consoleLine(let line):
            var shell = client
            shell.addCommandText(line)
            shell.addCommandText("\n")
        }
    }

    /// Runs the server's frame (`SV_Frame`).
    ///
    /// - Parameter milliseconds: The game time since the last frame.
    /// - Throws: `EngineError` when the server fails.
    private func runServerFrame(milliseconds: Int32) async throws(EngineError) {
        record(.serverFrame(milliseconds))
        let isParallel = client.variables.integer("com_parallel") != 0
        let turn = await server.runFrame(
            milliseconds: milliseconds, isParallel: isParallel, variables: client.variables)
        try absorb(turn)
    }

    /// Sends the packets the client queued: those for the local server through the loopback.
    ///
    /// Packets for other addresses wait for the network (Phase 15) and are dropped here.
    func sendClientPackets() {
        for packet in client.takeOutgoingPackets() where packet.address == .loopback {
            loopback.send(packet.packet, from: .client)
        }
    }

    /// Takes back what a piece of server work left: the variables, its text, its commands and whether a level runs.
    ///
    /// When the level stopped, the client disconnects from it, as `SV_Shutdown` called `CL_Disconnect` (`sv_init.c`).
    ///
    /// - Parameter turn: The work's turn.
    /// - Returns: The work's answer.
    /// - Throws: The work's error, after everything else is taken back, or `EngineError` when the client fails as it
    ///   disconnects.
    @discardableResult
    func absorb<Answer: Sendable>(_ turn: ServerTurn<Answer>) throws(EngineError) -> Answer {
        client.variables = turn.variables
        if !turn.output.isEmpty { client.print(turn.output) }
        var shell = client
        for command in turn.commands {
            switch command.timing {
            case .append: shell.addCommandText(command.text)
            // EXEC_NOW ran at once in 1.32b; it goes first in the buffer here, which runs before anything else.
            case .insert, .now: shell.insertCommandText(command.text)
            }
        }
        let wasRunning = isServerRunning
        isServerRunning = turn.isRunning
        client.isServerRunning = turn.isRunning
        if wasRunning, !turn.isRunning { try client.disconnectFromStoppedServer() }
        return try turn.result.get()
    }
}
