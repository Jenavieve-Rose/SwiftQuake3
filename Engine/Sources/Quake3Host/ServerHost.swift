// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation
public import Quake3Networking
public import Quake3Server
public import Quake3VM

/// The owner of the server on its actor, through which the host reaches it (`SV_*` as `common.c` calls them).
///
/// The host makes one at start-up (`SV_Init`) and keeps it for the engine's life. Every method takes the console
/// variables in and gives them back in a ``ServerTurn``, with what the server printed and the commands its game
/// queued. Packets cross through the ``LoopbackTransport`` both sides share: the server reads its end before its
/// frame and after the client's, and sends what it writes to the client's end at the close of each turn.
///
/// ```swift
/// let server = try await ServerHost(variables: variables, files: files, environment: environment,
///                                   translations: translations, loopback: loopback)
/// let turn = await server.runFrame(milliseconds: 16, isParallel: true, variables: variables)
/// ```
@ServerActor
public final class ServerHost {
    /// The server, or `nil` while a frame has it across a suspension.
    private var server: GameServer?

    /// The packets between the server and the client in this process.
    private let loopback: LoopbackTransport

    /// The variables the server registered when it was made, which the host takes with its first turn.
    public let startVariables: ConsoleVariables

    /// Creates the server, which registers its variables (`SV_Init`, `sv_init.c`).
    ///
    /// - Parameters:
    ///   - variables: The console variables, with the engine's already registered.
    ///   - files: The game's files, which the client shares.
    ///   - environment: The clocks and the source of checksum feeds.
    ///   - translations: The modules translated to Swift.
    ///   - loopback: The packets between this server and the client in the same process.
    /// - Throws: `EngineError.fatal` when there is no room for the server's variables.
    public init(
        variables: ConsoleVariables, files: GameFileSystem, environment: ServerEnvironment,
        translations: [any TranslatedModule.Type], loopback: LoopbackTransport
    ) throws(EngineError) {
        let server = try GameServer(
            variables: variables, files: files, environment: environment, translations: translations)
        startVariables = server.variables
        self.server = consume server
        self.loopback = loopback
    }

    /// Reads the packets the client sent through the loopback (`Com_RunAndTimeServerPacket`, `common.c`).
    ///
    /// Packets that arrive while no level runs are dropped, as `Com_EventLoop` dropped them.
    ///
    /// - Parameter variables: The console variables.
    /// - Returns: The turn, whose answer is the number of packets read.
    public func receivePackets(variables: ConsoleVariables) -> ServerTurn<Int> {
        perform(variables) { server throws(EngineError) in
            var count = 0
            while let packet = loopback.receive(at: .server) {
                guard server.variables.integer("sv_running") != 0 else { continue }
                try server.receive(packet, from: .loopback)
                count += 1
            }
            return count
        }
    }

    /// Runs the server's frame (`SV_Frame`, `sv_main.c`).
    ///
    /// - Parameters:
    ///   - milliseconds: The game time since the last frame, after `Com_ModifyMsec`.
    ///   - isParallel: A Boolean value that indicates whether clients' snapshots are built at the same time
    ///     (`com_parallel`).
    ///   - variables: The console variables.
    /// - Returns: The turn.
    public func runFrame(milliseconds: Int32, isParallel: Bool, variables: ConsoleVariables) async -> ServerTurn<Void> {
        // The frame suspends while clients' snapshots are built, so the server is taken out for it; the host never
        // starts other work on this actor meanwhile.
        guard var running = server.take() else { return busy(variables) }
        running.variables = variables
        running.isParallel = isParallel
        let result: Result<Void, EngineError>
        do {
            try await running.runFrame(milliseconds: milliseconds)
            result = .success(())
        } catch {
            result = .failure(error)
        }
        let turn = finish(result, from: running)
        server = consume running
        return turn
    }

    /// Runs one of the server's own commands, such as `map` or `kick` (`SV_AddOperatorCommands`, `sv_ccmds.c`).
    ///
    /// - Parameters:
    ///   - arguments: The command line.
    ///   - frameTime: The time of the host's frame (`com_frameTime`), which a new level takes for its number.
    ///   - execution: How a new level's game module runs, from `vm_game`.
    ///   - variables: The console variables.
    /// - Returns: The turn, whose answer is `true` if the server knew the command.
    public func execute(
        _ arguments: CommandArguments, frameTime: Int32, execution: VMExecution, variables: ConsoleVariables
    ) -> ServerTurn<Bool> {
        perform(variables) { server throws(EngineError) in
            server.execution = execution
            return try server.execute(arguments, frameTime: frameTime)
        }
    }

    /// Offers a line to the running game module (`SV_GameCommand`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - arguments: The command line.
    ///   - variables: The console variables.
    /// - Returns: The turn, whose answer is `true` if the module took the line.
    public func runGameCommand(_ arguments: CommandArguments, variables: ConsoleVariables) -> ServerTurn<Bool> {
        perform(variables) { server throws(EngineError) in try server.runGameCommand(arguments) }
    }

    /// Shuts the level down, telling the clients why (`SV_Shutdown`, `sv_init.c`).
    ///
    /// - Parameters:
    ///   - reason: The message the clients get, ending in a line break.
    ///   - variables: The console variables.
    /// - Returns: The turn.
    public func shutDown(_ reason: String, variables: ConsoleVariables) -> ServerTurn<Void> {
        perform(variables) { server throws(EngineError) in try server.shutDown(reason) }
    }

    /// Runs work on the server with the host's variables, and gathers what it left.
    ///
    /// - Parameters:
    ///   - variables: The console variables, which the server takes for the work.
    ///   - work: The work, which gets the server.
    /// - Returns: The turn.
    private func perform<Answer: Sendable>(
        _ variables: ConsoleVariables, _ work: (inout GameServer) throws(EngineError) -> Answer
    ) -> ServerTurn<Answer> {
        guard var running = server.take() else { return busy(variables) }
        running.variables = variables
        let result: Result<Answer, EngineError>
        do {
            result = .success(try work(&running))
        } catch {
            result = .failure(error)
        }
        let turn = finish(result, from: running)
        server = consume running
        return turn
    }

    /// Returns the turn of work that found the server taken by a frame, which the host's order never allows.
    ///
    /// - Parameter variables: The console variables, given back unchanged.
    /// - Returns: A turn whose result is a fatal error.
    private func busy<Answer: Sendable>(_ variables: ConsoleVariables) -> ServerTurn<Answer> {
        ServerTurn(
            variables: variables, output: "", commands: [], isRunning: variables.integer("sv_running") != 0,
            result: .failure(.fatal("ServerHost: the server was asked to work during its own frame")))
    }

    /// Sends the server's packets to the client's end of the loopback and makes the turn.
    ///
    /// Packets for other addresses wait for the network (Phase 15) and are dropped here.
    ///
    /// - Parameters:
    ///   - result: The work's answer or error.
    ///   - server: The server after the work.
    /// - Returns: The turn.
    private func finish<Answer: Sendable>(
        _ result: Result<Answer, EngineError>, from server: borrowing GameServer
    ) -> ServerTurn<Answer> {
        for packet in server.takeOutgoingPackets() where packet.address == .loopback {
            loopback.send(packet.bytes, from: .server)
        }
        return ServerTurn(
            variables: server.variables, output: server.takeOutput(), commands: server.takeConsoleCommands(),
            isRunning: server.variables.integer("sv_running") != 0, result: result)
    }
}
