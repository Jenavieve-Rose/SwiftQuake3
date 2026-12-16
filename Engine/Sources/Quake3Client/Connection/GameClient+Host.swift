// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation
import Quake3Networking

/// A command that the client can't run itself and hands to the host, which runs it on the server.
///
/// In 1.32b the server's commands sat in the same table as the client's, and `Cmd_ExecuteString` (`cmd.c`) ran
/// them in place. Here the server lives on its own actor, so the client's command buffer stops at such a line and
/// ``GameClient/runCommandsUntilHostRequest()`` returns it; the host runs it on the server, then runs the rest of
/// the buffer.
///
/// ```swift
/// while let request = try client.runCommandsUntilHostRequest() {
///     switch request {
///     case .serverCommand(let arguments): try server.execute(arguments, frameTime: now)
///     case .gameCommand(let arguments): if try !server.runGameCommand(arguments) { try client.forwardPastGame(arguments) }
///     }
/// }
/// ```
public enum HostRequest: Equatable, Sendable {
    /// One of the server's own commands, such as `map` or `kick`, which ``GameClient/registerServerCommands(_:)``
    /// named.
    case serverCommand(CommandArguments)

    /// A line that no command, variable or cgame command took, which the local server's game module gets next
    /// (`SV_GameCommand`, `sv_game.c`).
    case gameCommand(CommandArguments)

    /// One of the host's own commands, such as `quit`, which ``GameClient/registerHostCommands(_:)`` named.
    case hostCommand(CommandArguments)
}

extension GameClient {
    /// Adds commands of the given names whose lines go to the host's server.
    ///
    /// Each one stops the command buffer and becomes a ``HostRequest/serverCommand(_:)``. Completion and
    /// `cmdlist` see them like the client's own commands, as they saw the server's in 1.32b.
    ///
    /// ```swift
    /// client.registerServerCommands(["map", "devmap", "killserver"])
    /// ```
    ///
    /// - Parameter names: The commands' names, as `SV_AddOperatorCommands` (`sv_ccmds.c`) adds them.
    public func registerServerCommands(_ names: [String]) {
        for name in names {
            shell.addCommand(name) { arguments, client in client.hostRequest = .serverCommand(arguments) }
        }
    }

    /// Adds commands of the given names whose lines go to the host itself (the commands of `common.c`).
    ///
    /// ```swift
    /// client.registerHostCommands(["quit", "writeconfig"])
    /// ```
    ///
    /// - Parameter names: The commands' names.
    public func registerHostCommands(_ names: [String]) {
        for name in names {
            shell.addCommand(name) { arguments, client in client.hostRequest = .hostCommand(arguments) }
        }
    }

    /// Runs the command buffer until it is empty, waits, or reaches a line for the host (`Cbuf_Execute`, `cmd.c`).
    ///
    /// Call it again after handling the request: the rest of the buffer is still there.
    ///
    /// ```swift
    /// while let request = try client.runCommandsUntilHostRequest() { try handle(request) }
    /// ```
    ///
    /// - Returns: The line that stopped the buffer, or `nil` when the buffer has nothing more to run now.
    /// - Throws: `EngineError` when a command fails.
    public func runCommandsUntilHostRequest() throws(EngineError) -> HostRequest? {
        var shell = shell
        defer { hostRequest = nil }
        while hostRequest == nil, let line = commandBuffer.nextLine() {
            if !line.isEmpty { try shell.executeNow(line) }
        }
        return hostRequest
    }

    /// Gets ready for the local server to load a level: connects to it and shuts the modules and renderer down
    /// (`CL_MapLoading` and then `CL_ShutdownAll`, `cl_main.c`, as `SV_SpawnServer` calls them).
    ///
    /// A client already connected to the local server stays connected and only shows the loading screen again.
    /// Otherwise it disconnects, and starts connecting to the loopback address at once: the local server needs no
    /// challenge. The renderer, user interface and sound start again once the new game state has arrived.
    ///
    /// ```swift
    /// try client.prepareForLocalServer()
    /// try server.spawn("q3dm1", frameTime: now)
    /// ```
    ///
    /// - Throws: `EngineError` when a module fails as it stops.
    public func prepareForLocalServer() throws(EngineError) {
        guard variables.integer("cl_running") != 0 else { return }
        closeConsole()
        keyCatchers = []
        if state >= .connected, serverName.matchesIgnoringCase("localhost") {
            state = .connected
            updateInformation = ""
            connection.serverMessage = ""
            level.gameState = GameStateText()
            connection.lastPacketSentTime = -9999
            try updateScreen()
        } else {
            try setVariable("nextmap", to: "")
            try disconnect(showingMainMenu: true)
            serverName = "localhost"
            state = .challenging
            keyCatchers = []
            try updateScreen()
            connection.connectTime = -Self.retransmitTimeout
            connection.serverAddress = .loopback
            try resendConnection()
        }
        try shutdownAll()
    }

    /// Disconnects because the local server stopped (`CL_Disconnect( qfalse )`, as `SV_Shutdown` calls it,
    /// `sv_init.c`).
    ///
    /// ```swift
    /// try server.shutDown("killserver")
    /// try client.disconnectFromStoppedServer()
    /// ```
    ///
    /// A client on its way to another server is left alone: in 1.32b `connect` stopped the local server at once,
    /// before it started connecting, while here the server stops at its next frame.
    ///
    /// - Throws: `EngineError` when a module fails as it stops.
    public func disconnectFromStoppedServer() throws(EngineError) {
        guard variables.integer("cl_running") != 0 else { return }
        if let address = connection.serverAddress, address != .loopback { return }
        try disconnect(showingMainMenu: false)
    }
}

extension GameClient {
    /// Stops the client for good, when the engine quits (`CL_Shutdown`, `cl_main.c`).
    ///
    /// It disconnects, then shuts the sound system, the renderer and the user interface down, and marks the client
    /// stopped. A second call does nothing, as id's `recursive` guard prints and returns.
    ///
    /// ```swift
    /// try client.shutDown()
    /// ```
    ///
    /// - Throws: `EngineError` when the user interface fails as it ends.
    public func shutDown() throws(EngineError) {
        print("----- CL_Shutdown -----\n")
        guard variables.integer("cl_running") != 0 else { return print("-----------------------\n") }
        try disconnect(showingMainMenu: true)
        sound.shutdown()
        renderer.shutdown(destroyingWindow: true)
        isRendererStarted = false
        try shutdownUserInterface()
        isUserInterfaceStarted = false
        try setVariable("cl_running", to: "0")
        print("-----------------------\n")
    }
}
