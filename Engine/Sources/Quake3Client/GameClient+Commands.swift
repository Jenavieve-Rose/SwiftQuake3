// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The most players a game has (`MAX_CLIENTS`, `q_shared.h`).
    static let playerLimit: Int32 = 64

    /// Runs a line no command or variable took: the cgame's commands, then the user interface's, then the server's
    /// (the last steps of `Cmd_ExecuteString`, `cmd.c`).
    ///
    /// - Parameter arguments: The line's words.
    /// - Throws: `EngineError` when a module fails or the reliable commands overflow.
    public func forward(_ arguments: CommandArguments) throws(EngineError) {
        let previous = self.arguments
        self.arguments = arguments
        defer { self.arguments = previous }
        if clientGame != nil, try callClientGame(.consoleCommand) != 0 { return }
        if routesCommandsToHost, isServerRunning {
            // Cmd_ExecuteString offers the line to the local server's game (SV_GameCommand) before the UI: the
            // game is on the host's server, so the buffer stops here and the host goes on with it.
            hostRequest = .gameCommand(arguments)
            return
        }
        try forwardPastGame(arguments)
    }

    /// Offers a line to the user interface and then sends it to the server, the steps of `Cmd_ExecuteString`
    /// (`cmd.c`) that follow the local game's.
    ///
    /// The host calls this for a ``HostRequest/gameCommand(_:)`` that the game module did not take.
    ///
    /// ```swift
    /// if try !server.runGameCommand(arguments) { try client.forwardPastGame(arguments) }
    /// ```
    ///
    /// - Parameter arguments: The line's words.
    /// - Throws: `EngineError` when the user interface fails or the reliable commands overflow.
    public func forwardPastGame(_ arguments: CommandArguments) throws(EngineError) {
        let previous = self.arguments
        self.arguments = arguments
        defer { self.arguments = previous }
        if userInterface != nil, try callUserInterface(.consoleCommand, realTime) != 0 { return }
        try forwardCommandToServer(arguments)
    }

    /// Sends a line the client doesn't know to the server, which may (`CL_ForwardCommandToServer`).
    ///
    /// - Parameter arguments: The line's words.
    /// - Throws: `EngineError` when the reliable commands overflow.
    private func forwardCommandToServer(_ arguments: CommandArguments) throws(EngineError) {
        let command = arguments[0]
        guard !command.hasPrefix("-") else { return }
        if connection.isPlayingDemo || state < .connected || command.hasPrefix("+") {
            return print("Unknown command \"\(command)\"\n")
        }
        try addReliableCommand(arguments.count > 1 ? arguments.original : command)
    }

    /// Sends the rest of the line to the server as it is (`CL_ForwardToServer_f`).
    ///
    /// - Parameter arguments: The command: `cmd <text>`.
    /// - Throws: `EngineError` when the reliable commands overflow.
    func forwardToServer(_ arguments: CommandArguments) throws(EngineError) {
        guard state == .active, !connection.isPlayingDemo else { return print("Not connected to a server.\n") }
        if arguments.count > 1 { try addReliableCommand(arguments.joined(from: 1)) }
    }

    /// Prints the configuration strings that are set (`CL_Configstrings_f`).
    func listConfigurationStrings() {
        guard state == .active else { return print("Not connected to a server.\n") }
        for index in 0..<GameStateText.count where level.gameState.offsets[index] != 0 {
            print(index.paddedText(width: 4) + ": " + level.gameState.string(at: index) + "\n")
        }
    }

    /// Prints the state, the server and the player's information (`CL_Clientinfo_f`).
    func printClientInformation() {
        print("--------- Client Information ---------\n")
        print("state: \(state.rawValue)\n")
        print("Server: \(serverName)\n")
        print("User info settings:\n")
        print(InfoString.printedPairs(of: variables.infoString(of: .userInfo, size: .standard).text))
        print("--------------------------------------\n")
    }

    /// Starts the sound system again, then the renderer and the modules (`CL_Snd_Restart_f`).
    ///
    /// - Throws: `EngineError` when a module fails.
    func restartSound() throws(EngineError) {
        sound.shutdown()
        sound.start()
        try restartVideo()
    }

    /// Starts the renderer, the user interface and the cgame again, as a change of video mode needs
    /// (`CL_Vid_Restart_f`).
    ///
    /// - Throws: `EngineError` when a module fails.
    func restartVideo() throws(EngineError) {
        sound.stopAllSounds()
        try shutdownUserInterface()
        try shutdownClientGame()
        renderer.shutdown(destroyingWindow: true)
        isConnectedToPureServer = false
        files.forgetReferences([.userInterface, .clientGame])
        try restartFilesIfNeeded()
        isRendererStarted = false
        isUserInterfaceStarted = false
        isClientGameStarted = false
        isSoundRegistered = false
        try setVariable("cl_paused", to: "0")
        if !isServerRunning {
            try closeAllCinematics()
            print("Hunk_Clear: reset the hunk ok\n")
        }
        print("----- Initializing Renderer ----\n-------------------------------\n")
        try setVariable("cl_paused", to: "0")
        try startHunkUsers()
        if state > .connected, state != .cinematic {
            isClientGameStarted = true
            try startClientGame()
            try sendPureChecksums()
        }
    }

    /// Sets or prints a variable of the client's environment (`CL_Setenv_f`).
    ///
    /// The variables are the client's own, over the process's: id's `putenv` changed the whole process's.
    ///
    /// - Parameter arguments: The command: `setenv <name> [value…]`.
    func setEnvironment(_ arguments: CommandArguments) {
        if arguments.count > 2 {
            environmentVariables[arguments[1]] = (2..<arguments.count).map { arguments[$0] + " " }.joined()
        } else if arguments.count == 2 {
            let name = arguments[1]
            if let value = environmentVariables[name] ?? ProcessInfo.processInfo.environment[name] {
                print("\(name)=\(value)\n")
            } else {
                print("\(name) undefined\n")
            }
        }
    }

    /// Sets the player's model and head, or prints the model (`CL_SetModel_f`).
    ///
    /// - Parameter arguments: The command: `model [name]`.
    /// - Throws: `EngineError` when the variables can't be set.
    func setModel(_ arguments: CommandArguments) throws(EngineError) {
        let name = arguments.count > 1 ? arguments[1] : ""
        guard name.isEmpty else {
            try setVariable("model", to: name)
            try setVariable("headmodel", to: name)
            return
        }
        print("model is set to \(String(variables.string("model").prefix(255)))\n")
    }

    /// Sends a command to a server's operator console (`CL_Rcon_f`).
    ///
    /// - Parameter arguments: The command: `rcon <command…>`.
    func remoteCommand(_ arguments: CommandArguments) {
        let address: NetworkAddress
        if state >= .connected, let server = connection.serverAddress {
            address = server
        } else {
            let text = variables.string("rconAddress")
            guard !text.isEmpty, let parsed = NetworkAddress(text) else {
                return print("You must either be connected,\nor set the 'rconAddress' cvar\nto issue rcon commands\n")
            }
            address = parsed
        }
        let command = String(arguments.original.drop { $0 == " " }.dropFirst(5))
        let message = ConnectionlessMessage.remoteCommand(password: variables.string("rconPassword"), command: command)
        send(message.packet, to: address)
    }

    /// Closes the console at once, with its line cleared (`Con_Close`, `cl_console.c`).
    func closeConsole() {
        consoleField.clear()
        console.clearNotify()
        keyCatchers.remove(.console)
        console.finalFraction = 0
        console.displayFraction = 0
    }

    /// Opens or closes the console; closing the full-screen console while disconnected starts the demos again
    /// (`Con_ToggleConsole_f`).
    func toggleConsole() {
        if state == .disconnected, keyCatchers == .console {
            shell.addCommandText("d1\n")
            keyCatchers = []
            return
        }
        consoleField.clear()
        console.clearNotify()
        keyCatchers.formSymmetricDifference(.console)
    }

    /// Opens the chat line: to everyone, the team, the player under the crosshair or the last attacker
    /// (`Con_MessageMode_f` to `Con_MessageMode4_f`).
    ///
    /// - Parameter mode: 1 for everyone, 2 for the team, 3 for the player under the crosshair, 4 for the last
    ///   attacker.
    /// - Throws: `EngineError` when the cgame fails.
    func openChat(mode: Int) throws(EngineError) {
        chatPlayer = -1
        if mode >= 3 {
            let player = try callClientGame(mode == 3 ? .crosshairPlayer : .lastAttacker)
            guard player >= 0, player < Self.playerLimit else { return }
            chatPlayer = player
        }
        isTeamChat = mode == 2
        chatField.clear()
        chatField.visibleWidth = mode == 2 ? 25 : 30
        keyCatchers.formSymmetricDifference(.message)
    }

    /// Writes the console's text to a file, without the empty lines at the start (`Con_Dump_f`).
    ///
    /// - Parameter arguments: The command: `condump <file>`.
    func dumpConsole(_ arguments: CommandArguments) {
        guard arguments.count == 2 else { return print("usage: condump <filename>\n") }
        print("Dumped console text to \(arguments[1]).\n")
        let current = console.current
        var number = current - GameConsole.lineCount + 1
        while number <= current, console.line(number).allSatisfy({ $0 & 0xff == 0x20 }) { number += 1 }
        var bytes: [UInt8] = []
        for line in number...max(number, current) where line <= current {
            var text = console.line(line).map { UInt8(truncatingIfNeeded: $0) }
            while text.last == 0x20 { text.removeLast() }
            bytes += text + [0x0A]
        }
        if !files.save(bytes, to: arguments[1]) { print("ERROR: couldn't open.\n") }
    }
}
