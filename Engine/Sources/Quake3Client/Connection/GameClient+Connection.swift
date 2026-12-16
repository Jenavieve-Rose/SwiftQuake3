// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The milliseconds between connection requests (`RETRANSMIT_TIMEOUT`, `client.h`).
    static let retransmitTimeout: Int32 = 3000

    /// Starts connecting to a server (`CL_Connect_f`, `cl_main.c`).
    ///
    /// Asking for a message of the day is left out: the client has no update server.
    ///
    /// - Parameter arguments: The command: `connect <server>`.
    /// - Throws: `EngineError` when the modules fail while the client disconnects.
    func connect(_ arguments: CommandArguments) throws(EngineError) {
        guard arguments.count == 2 else { return print("usage: connect [server]\n") }
        try setVariable("ui_singlePlayerActive", to: "0")
        connection.serverMessage = ""
        let server = arguments[1]
        try setVariable("sv_killserver", to: "1")
        try disconnect(showingMainMenu: true)
        closeConsole()
        serverName = server
        guard let address = NetworkAddress(server) else {
            print("Bad server address\n")
            state = .disconnected
            return
        }
        connection.serverAddress = address
        print("\(server) resolved to \(Self.resolvedText(address))\n")
        state = address == .loopback ? .challenging : .connecting
        keyCatchers = []
        connection.connectTime = -99999
        connection.connectPacketCount = 0
        try setVariable("cl_currentServerAddress", to: server)
    }

    /// Returns an address as id's client prints it once resolved: four numbers and a port, `0.0.0.0:27960` for the
    /// loopback.
    ///
    /// - Parameter address: The address.
    /// - Returns: The text.
    private static func resolvedText(_ address: NetworkAddress) -> String {
        switch address {
        case .ipv4(let bytes, let port): "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3]):\(port)"
        case .loopback: "0.0.0.0:\(NetworkAddress.standardPort)"
        default: address.description
        }
    }

    /// Connects again to the last server (`CL_Reconnect_f`).
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    func reconnect() throws(EngineError) {
        guard !serverName.isEmpty, serverName != "localhost" else { return print("Can't reconnect to localhost.\n") }
        try setVariable("ui_singlePlayerActive", to: "0")
        shell.addCommandText("connect \(serverName)\n")
    }

    /// Sends the next challenge or connection request, every three seconds until the server answers
    /// (`CL_CheckForResend`).
    ///
    /// - Throws: `EngineError` when the player's information can't be written.
    func resendConnection() throws(EngineError) {
        guard !connection.isPlayingDemo, state == .connecting || state == .challenging,
            let address = connection.serverAddress
        else { return }
        guard realTime &- connection.connectTime >= Self.retransmitTimeout else { return }
        connection.connectTime = realTime
        connection.connectPacketCount &+= 1
        if state == .connecting {
            send(ConnectionlessMessage.challengeRequest(nil).packet, to: address)
            return
        }
        let userInfo = variables.infoString(of: .userInfo, size: .standard)
        let request = ConnectionRequest(
            userInfo: userInfo, version: networkProtocol.rawValue,
            port: UInt16(truncatingIfNeeded: variables.integer("net_qport")), challenge: connection.challenge)
        send(ConnectionlessMessage.connectionRequest(request).packet, to: address)
        variables.modifiedFlags.remove(.userInfo)
    }

    /// Handles a packet from the network (`CL_PacketEvent`).
    ///
    /// - Parameters:
    ///   - packet: The packet's bytes.
    ///   - address: Who sent it.
    /// - Throws: `EngineError` when the message stops the level.
    public func receive(_ packet: [UInt8], from address: NetworkAddress) throws(EngineError) {
        connection.lastPacketTime = realTime
        if ConnectionlessMessage.isConnectionless(packet) { return try receiveConnectionless(packet, from: address) }
        guard state >= .connected else { return }
        guard packet.count >= 4 else { return print("\(address): Runt packet\n") }
        guard address == connection.serverAddress, var channel = connection.channel else {
            return printDeveloper("\(address):sequenced packet without connection\n")
        }
        channel.sentCommands = connection.reliableCommands
        let arrival = channel.receive(packet)
        connection.channel = channel
        guard case .message(let body) = arrival.outcome, let header = arrival.header else { return }
        connection.serverMessageSequence = header.sequence
        connection.lastPacketTime = realTime
        try parseServerMessage(body)
        if connection.recording != nil, !connection.isDemoWaiting {
            writeDemoMessage(body, sequence: header.sequence)
        }
    }

    /// Handles a packet outside the connection: the server's answers to connecting, prints and disconnections
    /// (`CL_ConnectionlessPacket`).
    ///
    /// - Parameters:
    ///   - packet: The packet's bytes, from the four bytes of 255.
    ///   - address: Who sent it.
    /// - Throws: `EngineError` when the modules fail while the client disconnects.
    private func receiveConnectionless(_ packet: [UInt8], from address: NetworkAddress) throws(EngineError) {
        guard let message = ConnectionlessMessage(packet: packet, from: .server) else {
            return printDeveloper("Unknown connectionless packet command.\n")
        }
        switch message {
        case .challengeResponse(let response):
            guard state == .connecting else { return print("Unwanted challenge response received.  Ignored.\n") }
            connection.challenge = response.challenge
            state = .challenging
            connection.connectPacketCount = 0
            connection.connectTime = -99999
            connection.serverAddress = address
            printDeveloper("challengeResponse: \(response.challenge)\n")
        case .connectionResponse:
            guard state < .connected else { return print("Dup connect received.  Ignored.\n") }
            guard state == .challenging else {
                return print("connectResponse packet while not connecting.  Ignored.\n")
            }
            guard let expected = connection.serverAddress, address.hasSameHost(as: expected) else {
                print("connectResponse from a different address.  Ignored.\n")
                return print("\(address) should have been \(connection.serverAddress?.description ?? "")\n")
            }
            connection.channel = ClientChannel(
                version: networkProtocol, port: UInt16(truncatingIfNeeded: variables.integer("net_qport")),
                challenge: connection.challenge)
            state = .connected
            connection.lastPacketSentTime = -9999
        case .disconnection:
            guard state >= .authorizing, address == connection.serverAddress,
                realTime &- connection.lastPacketTime >= 3000
            else { return }
            print("Server disconnected for unknown reason\n")
            try setVariable("com_errorMessage", to: "Server disconnected for unknown reason\n")
            try disconnect(showingMainMenu: true)
        case .echo(let text): send(ConnectionlessMessage.echo(text).packet, to: address)
        case .print(let text):
            connection.serverMessage = String(text.prefix(1023))
            print(text)
        default: printDeveloper("Unknown connectionless packet command.\n")
        }
    }

    /// Leaves the server or the demo: tells the server three times, and forgets the level (`CL_Disconnect`).
    ///
    /// - Parameter isShowingMainMenu: A Boolean value that indicates whether the user interface closes its menus,
    ///   which then open on the main menu.
    /// - Throws: `EngineError` when the user interface fails.
    func disconnect(showingMainMenu isShowingMainMenu: Bool) throws(EngineError) {
        try setVariable("r_uiFullScreen", to: "1")
        if connection.recording != nil { try stopRecording() }
        try setVariable("cl_downloadName", to: "")
        if let demo = connection.demo { files.close(demo.handle) }
        if isShowingMainMenu { try callUserInterface(.setActiveMenu, UserInterfaceMenu.none.rawValue) }
        try stopScreenCinematic()
        sound.clearBuffer()
        if state >= .connected {
            try addReliableCommand("disconnect")
            for _ in 0..<3 { try writePacketNow() }
        }
        level = ClientLevel()
        connection = ClientConnection()
        state = .disconnected
        try setVariable("sv_cheats", to: "1")
        isConnectedToPureServer = false
    }

    /// The `disconnect` command: an error that leaves the server (`CL_Disconnect_f`).
    ///
    /// - Throws: `EngineError.disconnect(_:)` while connected or playing a demo.
    func disconnectCommand() throws(EngineError) {
        try stopScreenCinematic()
        try setVariable("ui_singlePlayerActive", to: "0")
        if state != .disconnected, state != .cinematic { throw .disconnect("Disconnected from server") }
    }

    /// Recovers from an error that stopped the level: prints it, disconnects and starts the user interface again
    /// (the client's part of `Com_Error`, `common.c`).
    ///
    /// The host counts the errors, shuts its server down and turns the fourth quick error into a fatal one.
    ///
    /// ```swift
    /// do { try client.runFrame(milliseconds: 16) } catch { try client.recover(from: error) }
    /// ```
    ///
    /// - Parameter error: The error.
    /// - Throws: The error again when it is fatal; `EngineError` when the user interface can't be started again.
    public func recover(from error: EngineError) throws(EngineError) {
        try report(error)
        try resetAfterError()
    }

    /// Reports an error that stopped the level: prints it and keeps its message (the first part of `Com_Error`,
    /// `common.c`).
    ///
    /// The host calls this, shuts its server down, then calls ``resetAfterError()``, in id's order.
    ///
    /// ```swift
    /// try client.report(error)
    /// ```
    ///
    /// - Parameter error: The error.
    /// - Throws: The error again when it is fatal.
    public func report(_ error: EngineError) throws(EngineError) {
        try? files.allowOnlyArchives(withChecksums: "")
        switch error {
        case .fatal: throw error
        case .serverDisconnect: break
        case .drop(let text):
            try setVariable("com_errorMessage", to: text)
            print("********************\nERROR: \(text)\n********************\n")
        case .disconnect(let text): print("********************\nERROR: \(text)\n********************\n")
        }
    }

    /// Disconnects and starts the user interface again after an error (`CL_Disconnect( qtrue )` and
    /// `CL_FlushMemory`, as `Com_Error` calls them).
    ///
    /// ```swift
    /// try client.resetAfterError()
    /// ```
    ///
    /// - Throws: `EngineError` when the user interface can't be started again.
    public func resetAfterError() throws(EngineError) {
        try disconnect(showingMainMenu: true)
        try flushMemory()
    }
}
