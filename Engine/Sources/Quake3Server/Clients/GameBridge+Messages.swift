// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// What a client's messages carry: acknowledgements, reliable commands and moves (`sv_client.c`).
extension GameBridge {
    /// Carries out a message from a client (`SV_ExecuteClientMessage`).
    ///
    /// The message starts with the level it is for and what the client has received. A message for another level
    /// gets the game state again when the client can't have it; one for the level before a `map_restart` is
    /// ignored. Then come the client's new reliable commands and its moves.
    ///
    /// id's release builds, which this follows, pass over a message with a negative acknowledgement, and one that
    /// acknowledges commands too old to have been sent, which then counts as acknowledging them all. Its debug
    /// builds drop the client instead.
    ///
    /// - Parameters:
    ///   - body: The message, unscrambled, after the channel's header.
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func execute<Game: GameModule & ~Copyable>(_ body: [UInt8], from client: Int, in game: inout Game)
        throws(EngineError)
    {
        var message = MessageReader(body)
        let levelID = message.readLongOrEnd()
        clients[client].messageAcknowledge = message.readLongOrEnd()
        guard clients[client].messageAcknowledge >= 0 else { return }
        clients[client].reliableAcknowledge = message.readLongOrEnd()
        let oldest = clients[client].reliableSequence &- Int32(ReliableCommands.capacity)
        guard clients[client].reliableAcknowledge >= oldest else {
            clients[client].reliableAcknowledge = clients[client].reliableSequence
            return
        }
        let isDownloading = clients[client].channel.lastReceivedCommand.gameBytes.firstRange(of: Self.nextBlock) != nil
        if levelID != serverID, !isDownloading {
            if levelID >= restartedServerID, levelID < serverID {
                printDeveloper("\(clients[client].name) : ignoring pre map_restart / outdated client message\n")
            } else if clients[client].messageAcknowledge > clients[client].gamestateMessageNum {
                printDeveloper("\(clients[client].name) : dropped gamestate, resending\n")
                try sendGameState(to: client, in: &game)
            }
            return
        }
        var kind = message.readByteOrEnd()
        while kind == Int32(ClientMessageKind.command.rawValue) {
            guard try executeClientCommand(from: &message, of: client, in: &game),
                clients[client].connection != .zombie
            else { return }
            kind = message.readByteOrEnd()
        }
        switch kind {
        case Int32(ClientMessageKind.move.rawValue): try move(client, by: &message, isDelta: true, in: &game)
        case Int32(ClientMessageKind.moveWithoutDelta.rawValue):
            try move(client, by: &message, isDelta: false, in: &game)
        case Int32(ClientMessageKind.end.rawValue): break
        default: print("WARNING: bad command byte for client \(client)\n")
        }
    }

    /// Reads a reliable command from a client and carries it out unless it had it already (`SV_ClientCommand`).
    ///
    /// A client that skipped a command lost it, and is dropped. While a client is in the game, a server with
    /// `sv_floodProtect` and no client of its own takes at most one command a second from it to the game; the
    /// server's own commands, such as `userinfo`, still run.
    ///
    /// - Parameters:
    ///   - message: The message, at the command's number.
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Returns: `true` if the rest of the message can be read; `false` if the client was dropped.
    /// - Throws: `EngineError` when the module fails.
    private func executeClientCommand<Game: GameModule & ~Copyable>(
        from message: inout MessageReader, of client: Int, in game: inout Game
    ) throws(EngineError) -> Bool {
        let sequence = message.readLongOrEnd()
        let text = message.readText()
        let last = clients[client].lastClientCommand
        guard sequence > last else { return true }
        let name = clients[client].name
        printDeveloper("clientCommand: \(name) : \(sequence) : \(text)\n")
        if sequence > last &+ 1 {
            // id's count is two too many.
            print("Client \(name) lost \(sequence &- last &+ 1) clientCommands\n")
            try dropClient(client, reason: "Lost reliable commands", in: &game)
            return false
        }
        let isFlooding =
            variables.integer("cl_running") == 0 && clients[client].connection >= .active
            && variables.integer("sv_floodProtect") != 0 && time < clients[client].nextReliableTime
        clients[client].nextReliableTime = time &+ 1000
        try executeClientCommand(text, of: client, isPassedToGame: !isFlooding, in: &game)
        clients[client].lastClientCommand = sequence
        clients[client].channel.lastReceivedCommand = text
        return true
    }

    /// Carries out a command from a client: the server's own, or the game's (`SV_ExecuteClientCommand`).
    ///
    /// ```swift
    /// try bridge.executeClientCommand("userinfo \"\\name\\Visor\"", of: 0, isPassedToGame: true, in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The command.
    ///   - client: The client's number.
    ///   - isPassedToGame: Whether a command the server doesn't know goes to the game, which it does while the
    ///     level runs; otherwise it is ignored with a note.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func executeClientCommand<Game: GameModule & ~Copyable>(
        _ text: String, of client: Int, isPassedToGame: Bool, in game: inout Game
    ) throws(EngineError) {
        arguments = CommandArguments(tokenizing: text)
        let command = ClientCommand(rawValue: arguments[0])
        if let command { try perform(command, of: client, in: &game) }
        if isPassedToGame {
            if command == nil, state == .game { try game.command(client: client) }
        } else if command == nil {
            printDeveloper("client text ignored for \(clients[client].name): \(arguments[0])\n")
        }
    }

    /// Carries out one of the server's own commands from a client (`ucmds`).
    ///
    /// - Parameters:
    ///   - command: The command, whose words are in ``arguments``.
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    private func perform<Game: GameModule & ~Copyable>(_ command: ClientCommand, of client: Int, in game: inout Game)
        throws(EngineError)
    {
        switch command {
        case .userInfo:
            let text = arguments[1]
            clients[client].userInfo = String(gameBytes: text.gameBytes.prefix(ServerClient.userInfoCapacity - 1))
            userInfoChanged(client)
            try game.userInfoChanged(client: client)
        case .disconnect: try dropClient(client, reason: "disconnected", in: &game)
        case .resetPure:
            clients[client].isPureAuthentic = false
            clients[client].hasSentPureChecksums = false
        case .downloadDone:
            printDeveloper("clientDownload: \(clients[client].name) Done\n")
            try sendGameState(to: client, in: &game)
        case .pureChecksums: try verifyArchives(of: client, in: &game)
        case .download, .nextBlock, .stopDownload:
            // Phase 15 sends files (15.4); no client is downloading until then.
            break
        }
    }

    /// Reads a client's moves and lets the game run the new ones (`SV_UserMove`).
    ///
    /// The moves are scrambled with the level's checksum feed, the message the client last received and the last
    /// command it acknowledged. The first move after the game state puts the client in the world. On a pure server
    /// a client that hasn't proved its archives gets the game state again, or is dropped when its proof failed.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - message: The message, at the number of moves.
    ///   - isDelta: Whether the client can take its next snapshot as a change from the last one it received.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    private func move<Game: GameModule & ~Copyable>(
        _ client: Int, by message: inout MessageReader, isDelta: Bool, in game: inout Game
    ) throws(EngineError) {
        clients[client].deltaMessage = isDelta ? clients[client].messageAcknowledge : -1
        let count = message.readByteOrEnd()
        guard count >= 1 else { return print("cmdCount < 1\n") }
        guard count <= Self.maximumMovesInPacket else { return print("cmdCount > MAX_PACKET_USERCMDS\n") }
        let acknowledged = clients[client].reliableAcknowledge
        let key = UserCommand.key(
            checksumFeed: checksumFeed, acknowledgedMessage: clients[client].messageAcknowledge,
            lastServerCommand: clients[client][command: acknowledged])
        var moves: [UserCommand] = []
        var previous = UserCommand()
        for _ in 0..<count {
            // id reads a short message on past its end; this port stops at the last whole move.
            guard let next = try? message.readUserCommand(from: previous, key: key) else { break }
            moves.append(next)
            previous = next
        }
        guard let first = moves.first, let last = moves.last else { return }
        let frame = Int(clients[client].messageAcknowledge) & (ClientFrame.count - 1)
        clients[client].frames[frame].messageAcknowledged = time
        let isPure = variables.integer("sv_pure") != 0
        if isPure, !clients[client].isPureAuthentic, !clients[client].hasSentPureChecksums {
            if clients[client].connection == .active {
                printDeveloper("\(clients[client].name): didn't get cp command, resending gamestate\n")
                try sendGameState(to: client, in: &game)
            }
            return
        }
        if clients[client].connection == .primed { try enterWorld(client, by: first, in: &game) }
        if isPure, !clients[client].isPureAuthentic {
            return try dropClient(client, reason: "Cannot validate pure client!", in: &game)
        }
        guard clients[client].connection == .active else {
            clients[client].deltaMessage = -1
            return
        }
        // The first moves are usually ones the server had; their times leave them out.
        for move in moves where move.serverTime <= last.serverTime {
            guard move.serverTime > clients[client].lastCommand.serverTime else { continue }
            try think(client, by: move, in: &game)
        }
    }

    /// Lets the game move a client by one command (`SV_ClientThink`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - command: The command.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    private func think<Game: GameModule & ~Copyable>(_ client: Int, by command: UserCommand, in game: inout Game)
        throws(EngineError)
    {
        clients[client].lastCommand = command
        // The last command may have kicked the client.
        guard clients[client].connection == .active else { return }
        try game.think(client: client)
    }

    /// Puts a client that has the game state into the world (`SV_ClientEnterWorld`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - command: The client's first move, which becomes its last.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func enterWorld<Game: GameModule & ~Copyable>(_ client: Int, by command: UserCommand, in game: inout Game)
        throws(EngineError)
    {
        printDeveloper("Going from CS_PRIMED to CS_ACTIVE for \(clients[client].name)\n")
        clients[client].connection = .active
        setEntityNumber(of: client, in: &game)
        clients[client].hasEntity = true
        clients[client].deltaMessage = -1
        clients[client].nextSnapshotTime = time
        clients[client].lastCommand = command
        try game.begin(client: client)
    }

    /// The most moves one packet can carry (`MAX_PACKET_USERCMDS`, `qcommon.h`).
    private static let maximumMovesInPacket: Int32 = 32

    /// The command that asks for the next block of a download, which keeps a client on its old level.
    private static let nextBlock = Array("nextdl".utf8)
}

/// A command a client sends that the server carries out itself (`ucmds`, `sv_client.c`).
///
/// The raw value is the command's word, which must match exactly; any other word goes to the game.
enum ClientCommand: String, Sendable {
    /// New settings for the client.
    case userInfo = "userinfo"

    /// The client leaves.
    case disconnect = "disconnect"

    /// The checksums of the client's archives, for a pure server.
    case pureChecksums = "cp"

    /// The client asks to be checked again for a pure server.
    case resetPure = "vdr"

    /// The client asks for a file.
    case download = "download"

    /// The client has a block of a file and asks for the next.
    case nextBlock = "nextdl"

    /// The client stops downloading.
    case stopDownload = "stopdl"

    /// The client has finished downloading, and needs the game state again.
    case downloadDone = "donedl"
}
