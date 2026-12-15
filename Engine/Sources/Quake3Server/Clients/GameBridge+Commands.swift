// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// What the server sends its clients reliably, the game state, and how clients leave (`sv_main.c`,
/// `sv_client.c`, `sv_snapshot.c`).
extension GameBridge {
    /// Sends a reliable command to every client that has the game state (`SV_SendServerCommand` with no client).
    ///
    /// A dedicated server also prints a broadcast `print` on its console, with its line feeds written as `\n`.
    ///
    /// ```swift
    /// try bridge.sendServerCommand("print \"Fraglimit hit.\n\"", in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The command.
    ///   - game: The game module, which is told of a client dropped for too many commands.
    /// - Throws: `EngineError` when the module fails.
    func sendServerCommand<Game: GameModule & ~Copyable>(_ text: String, in game: inout Game) throws(EngineError) {
        let bytes = text.gameBytes.prefix(MessageWriter.maximumSize - 1)
        if variables.integer("dedicated") != 0, bytes.starts(with: Array("print".utf8)) {
            print("broadcast: \(Self.expandingLineFeeds(in: bytes))\n")
        }
        let text = String(gameBytes: bytes)
        for client in clients.indices where clients[client].connection >= .primed {
            try sendServerCommand(text, to: client, in: &game)
        }
    }

    /// Sends a reliable command to one client (`SV_AddServerCommand`).
    ///
    /// The command waits until the client acknowledges it. A client with 65 commands waiting is dropped, after a
    /// list of them is printed; the command that tells it why is the 66th, which goes in.
    ///
    /// - Parameters:
    ///   - text: The command. The client keeps its first 1,023 bytes.
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func sendServerCommand<Game: GameModule & ~Copyable>(_ text: String, to client: Int, in game: inout Game)
        throws(EngineError)
    {
        clients[client].reliableSequence &+= 1
        let sequence = clients[client].reliableSequence
        let acknowledged = clients[client].reliableAcknowledge
        if sequence &- acknowledged == Int32(ReliableCommands.capacity) + 1 {
            print("===== pending server commands =====\n")
            for number in (acknowledged + 1)...sequence {
                print("cmd \(Self.padded(number)): \(clients[client][command: number])\n")
            }
            print("cmd \(Self.padded(sequence + 1)): \(text)\n")
            try dropClient(client, reason: "Server command overflow", in: &game)
            return
        }
        clients[client][command: sequence] = text
    }

    /// Drops a client: tells everyone, lets the game remove its body, and frees a bot's slot (`SV_DropClient`).
    ///
    /// The slot becomes a zombie for a few seconds, so that the client's late packets aren't taken for a new
    /// client's; ``checkTimeouts()`` frees it. A slot that is already a zombie is left alone.
    ///
    /// ```swift
    /// try bridge.dropClient(0, reason: "was kicked", in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - reason: Why, which everyone is told after the client's name.
    ///   - game: The game module, which the drop calls while it may be waiting for a system call.
    /// - Throws: `EngineError` when the module fails.
    func dropClient<Game: GameModule & ~Copyable>(
        _ client: Int, reason: String, in game: inout Game
    ) throws(EngineError) {
        guard isClient(client), clients[client].connection != .zombie else { return }
        // Phase 15 forgets the client's challenge here (15.2), and stops its download (15.4).
        try sendServerCommand("print \"\(clients[client].name)^7 \(reason)\n\"", in: &game)
        printDeveloper("Going to CS_ZOMBIE for \(clients[client].name)\n")
        clients[client].connection = .zombie
        try game.disconnect(client: client)
        try sendServerCommand("disconnect \"\(reason)\"", to: client, in: &game)
        if clients[client].address == .bot { releaseBotSlot(client, in: &game) }
        // Clearing the settings can't fail.
        try? setUserInfo("", of: client)
        if !clients.contains(where: { $0.connection >= .connected }) { requestHeartbeat() }
    }

    /// Frees the slots of clients that have been zombies long enough, and drops clients silent for too long
    /// (`SV_CheckTimeouts`, `sv_main.c`).
    ///
    /// A zombie is freed after `sv_zombietime` seconds. A client that has sent nothing for `sv_timeout` seconds is
    /// dropped at the sixth check in a row that finds it so, so that a pause in a debugger doesn't drop it, and
    /// its slot is freed at once.
    ///
    /// - Parameter game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func checkTimeouts<Game: GameModule & ~Copyable>(in game: inout Game) throws(EngineError) {
        let dropPoint = time &- 1000 &* variables.integer("sv_timeout")
        let zombiePoint = time &- 1000 &* variables.integer("sv_zombietime")
        for client in clients.indices {
            // Times can be wrong across a change of level.
            if clients[client].lastPacketTime > time { clients[client].lastPacketTime = time }
            if clients[client].connection == .zombie, clients[client].lastPacketTime < zombiePoint {
                printDeveloper("Going from CS_ZOMBIE to CS_FREE for client \(client)\n")
                clients[client].connection = .free
                continue
            }
            guard clients[client].connection >= .connected, clients[client].lastPacketTime < dropPoint else {
                clients[client].timeoutCount = 0
                continue
            }
            clients[client].timeoutCount &+= 1
            if clients[client].timeoutCount > Self.timeoutChecks {
                try dropClient(client, reason: "timed out", in: &game)
                clients[client].connection = .free
            }
        }
    }

    /// Sends a client the game state: its waiting commands, every configstring and every baseline
    /// (`SV_SendClientGameState`, `sv_client.c`).
    ///
    /// The client becomes primed, and its pure check starts again. The message ends with the client's number and
    /// the level's checksum feed.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func sendGameState<Game: GameModule & ~Copyable>(to client: Int, in game: inout Game) throws(EngineError) {
        printDeveloper("SV_SendClientGameState() for \(clients[client].name)\n")
        printDeveloper("Going from CS_CONNECTED to CS_PRIMED for \(clients[client].name)\n")
        clients[client].connection = .primed
        clients[client].isPureAuthentic = false
        clients[client].hasSentPureChecksums = false
        clients[client].gamestateMessageNum = clients[client].channel.channel.outgoingSequence
        var message = MessageWriter()
        message.write(clients[client].lastClientCommand)
        writeServerCommands(of: client, in: &message)
        message.write(ServerMessageKind.gameState.rawValue)
        message.write(clients[client].reliableSequence)
        for index in 0..<ConfigurationStrings.count where !configurationStrings[index].isEmpty {
            message.write(ServerMessageKind.configurationString.rawValue)
            message.write(Int16(index))
            message.write(configurationStrings[index], limit: .big)
        }
        for case let baseline? in baselines where baseline.number != 0 {
            message.write(ServerMessageKind.baseline.rawValue)
            message.write(baseline, from: EntityState(), isForced: true)
        }
        message.write(ServerMessageKind.end.rawValue)
        message.write(Int32(client))
        message.write(checksumFeed)
        sendMessage(message, to: client)
    }

    /// Writes the reliable commands a client hasn't acknowledged (`SV_UpdateServerCommandsToClient`,
    /// `sv_snapshot.c`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - message: The message they go in.
    func writeServerCommands(of client: Int, in message: inout MessageWriter) {
        let sequence = clients[client].reliableSequence
        var number = clients[client].reliableAcknowledge &+ 1
        while number <= sequence {
            message.write(ServerMessageKind.command.rawValue)
            message.write(number)
            message.write(clients[client][command: number])
            number &+= 1
        }
        clients[client].reliableSent = sequence
    }

    /// Sends a message on a client's channel, and works out when the client's next snapshot may go
    /// (`SV_SendMessageToClient`, `sv_snapshot.c`).
    ///
    /// A client on the loopback, or on the same network while `sv_lanForceRate` is set, gets a snapshot every
    /// frame. Any other client waits for its rate to pass the message, or for its time between snapshots if that
    /// is longer; while it is joining it waits at least a second.
    ///
    /// - Parameters:
    ///   - message: The message, without its end byte.
    ///   - client: The client's number.
    func sendMessage(_ message: MessageWriter, to client: Int) {
        let frame = Int(clients[client].channel.channel.outgoingSequence) & (ClientFrame.count - 1)
        clients[client].frames[frame].messageSize = Int32(message.count)
        clients[client].frames[frame].messageSent = time
        clients[client].frames[frame].messageAcknowledged = -1
        transmit(message, to: client)
        let address = clients[client].address
        if address == .loopback || (variables.integer("sv_lanForceRate") != 0 && isLocalNetwork(address)) {
            clients[client].nextSnapshotTime = time &- 1
            return
        }
        var wait = rateMsec(of: client, messageSize: Int32(message.count))
        clients[client].isRateDelayed = wait >= clients[client].snapshotMsec
        wait = max(wait, clients[client].snapshotMsec)
        clients[client].nextSnapshotTime = time &+ wait
        // A large first message may already have put the next snapshot more than a second away.
        if clients[client].connection != .active, clients[client].nextSnapshotTime < time &+ 1000 {
            clients[client].nextSnapshotTime = time &+ 1000
        }
    }

    /// Returns the milliseconds a client's rate takes to pass a message (`SV_RateMsec`, `sv_snapshot.c`).
    ///
    /// A packet is never longer than 1,500 bytes, and each has 48 bytes of headers. `sv_maxRate`, when set, caps
    /// every client's rate; a value below 1,000 is raised to 1,000 first.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - messageSize: The size of the message in bytes.
    /// - Returns: The milliseconds.
    func rateMsec(of client: Int, messageSize: Int32) -> Int32 {
        var rate = clients[client].rate
        if variables.integer("sv_maxRate") != 0 {
            if variables.integer("sv_maxRate") < 1000 { _ = try? variables.set("sv_MaxRate", to: "1000") }
            rate = min(rate, variables.integer("sv_maxRate"))
        }
        // A rate of 0 would make id divide by zero; userInfoChanged keeps every client at 1,000 or more.
        return (min(messageSize, 1500) &+ Self.headerRateBytes) &* 1000 / max(rate, 1)
    }

    /// Returns a number right-aligned in five places, as `%5d` prints it.
    ///
    /// - Parameter number: The number.
    /// - Returns: The text.
    private static func padded(_ number: Int32) -> String {
        let text = "\(number)"
        return String(repeating: " ", count: max(5 - text.count, 0)) + text
    }

    /// Returns a command as one line, with each line feed written as `\n`, up to 1,021 bytes
    /// (`SV_ExpandNewlines`, `sv_main.c`).
    ///
    /// - Parameter bytes: The command's bytes.
    /// - Returns: The line.
    private static func expandingLineFeeds(in bytes: some Collection<UInt8>) -> String {
        var line: [UInt8] = []
        for byte in bytes {
            guard line.count < 1021 else { break }
            line += byte == UInt8(ascii: "\n") ? Array("\\n".utf8) : [byte]
        }
        return String(gameBytes: line)
    }

    /// The bytes of headers each packet adds, for working out rates (`HEADER_RATE_BYTES`, `server.h`).
    private static let headerRateBytes: Int32 = 48

    /// The checks in a row that must find a client silent before it is dropped.
    private static let timeoutChecks: Int32 = 5
}
