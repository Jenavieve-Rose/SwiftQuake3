// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

extension GameHost {
    /// The server commands that start a level, before which the client gets ready for it (`CL_MapLoading`).
    private static let levelCommands: Set<String> = ["map", "devmap", "spmap", "spdevmap"]

    /// Runs the command buffer, handing its server and game commands to the server as they come (`Cbuf_Execute`).
    ///
    /// - Throws: `EngineError` when a command fails, on the client or the server.
    func runCommands() async throws(EngineError) {
        record(.commands)
        while let request = try client.runCommandsUntilHostRequest() {
            switch request {
            case .serverCommand(let arguments): try await runServerCommand(arguments)
            case .gameCommand(let arguments):
                let turn = await server.runGameCommand(arguments, variables: client.variables)
                if try !absorb(turn) { try client.forwardPastGame(arguments) }
            case .hostCommand(let arguments): try runHostCommand(arguments)
            }
            sendClientPackets()
        }
        sendClientPackets()
    }

    /// Runs one of the server's own commands on the server.
    ///
    /// A command that starts a level gets the client ready first, when the map exists: `SV_SpawnServer`
    /// (`sv_init.c`) called `CL_MapLoading` and `CL_ShutdownAll` itself, once it had checked the map.
    ///
    /// ```swift
    /// try await host.runServerCommand(CommandArguments(tokenizing: "map q3dm1"))
    /// ```
    ///
    /// - Parameter arguments: The command line.
    /// - Throws: `EngineError` when the client or the server fails.
    func runServerCommand(_ arguments: CommandArguments) async throws(EngineError) {
        record(.serverCommand(arguments[0]))
        let name = arguments[0].lowercasedASCII
        if Self.levelCommands.contains(name), (try? files.contents(of: "maps/\(arguments[1]).bsp")) ?? nil != nil {
            try client.prepareForLocalServer()
        }
        let turn = await server.execute(
            arguments, frameTime: frameTime, execution: client.execution(of: .game), variables: client.variables)
        try absorb(turn)
    }

    /// Recovers from an error as `Com_Error` (`common.c`) did: a drop or a disconnection shuts the local server
    /// down and sends the client back to the menu; a fatal error, or the fourth error in quick succession, stops
    /// the engine.
    ///
    /// ```swift
    /// do { try await runCommands() } catch { await recover(from: error) }
    /// ```
    ///
    /// - Parameter error: The error a step of the frame threw.
    func recover(from error: EngineError) async {
        let error = escalation.escalate(error, at: link.milliseconds())
        do {
            if case .fatal(let message) = error {
                try await stop(fatally: message)
                return
            }
            try client.report(error)
            switch error {
            case .drop(let message), .disconnect(let message):
                let turn = await server.shutDown("Server crashed: \(message)\n", variables: client.variables)
                try absorb(turn)
            case .fatal, .serverDisconnect: break
            }
            try client.resetAfterError()
            sendClientPackets()
        } catch {
            // Sys_Error: an error while recovering from one ends the engine.
            fatalError = "recursive error after: \(error.message)"
        }
    }

    /// Shuts the server and the client down when the player quits (`Com_Quit_f`).
    ///
    /// The server goes first with id's message, then the client; after a fatal error nothing is shut down, as
    /// id's `com_errorEntered` check skips it.
    ///
    /// ```swift
    /// if host.isQuitRequested { await host.shutDown() }
    /// ```
    public func shutDown() async {
        guard fatalError == nil else { return }
        do throws(EngineError) {
            if isServerRunning {
                try absorb(await server.shutDown("Server quit\n", variables: client.variables))
            }
            try client.shutDown()
        } catch {
            client.print("Error while quitting: \(error.message)\n")
        }
        publishStatus()
    }

    /// Shuts the server down after a fatal error and stops the engine (the last case of `Com_Error`).
    ///
    /// - Parameter message: The error's message.
    /// - Throws: `EngineError` when the server fails as it shuts down.
    private func stop(fatally message: String) async throws(EngineError) {
        client.print("********************\nERROR: \(message)\n********************\n")
        let turn = await server.shutDown("Server fatal crashed: \(message)\n", variables: client.variables)
        fatalError = message
        try absorb(turn)
    }
}
