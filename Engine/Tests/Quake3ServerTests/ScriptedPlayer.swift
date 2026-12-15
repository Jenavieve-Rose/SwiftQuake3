// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// A player as the server sees one, played as the capture harness plays it (`Reference/id/server_clients.c`).
///
/// It is not the game's client, which comes in Phase 8: it keeps what id's client keeps to talk to a server
/// (`clientConnection_t`), writes its packets as `CL_WritePacket` does and reads of the server's only the reliable
/// commands and the game state. Its moves are drawn from id's `Q_rand`, so a script gives only a seed.
///
/// ```swift
/// var player = ScriptedPlayer(port: 1001)
/// let request = ScriptedPlayer.connectionPacket(userInfo: "\\name\\Alice", port: 1001)
/// let packet = try player.send(moves: 1, isDelta: false, firstTime: 400, step: 16, seed: 1)
/// ```
struct ScriptedPlayer {
    /// What the player read of a game state (`CL_ParseGamestate`).
    struct GameState: Equatable {
        /// The number of the last reliable command the server had sent when it wrote the game state.
        var commandSequence: Int32

        /// How many configstrings it held.
        var configurationStringCount: Int

        /// How many baselines it held.
        var baselineCount: Int

        /// The player's client number.
        var client: Int32

        /// The level's checksum feed.
        var checksumFeed: Int32

        /// The server id in the system information.
        var serverID: Int32
    }

    /// The player's channel, which holds its commands and the server's for the scrambles.
    var channel: ClientChannel

    /// The level the player thinks it is on, from the last game state (`cl.serverId`).
    var serverID: Int32 = 0

    /// The channel sequence of the last message from the server (`clc.serverMessageSequence`).
    var serverMessageSequence: Int32 = 0

    /// The number of the last reliable command from the server (`clc.serverCommandSequence`).
    var serverCommandSequence: Int32 = 0

    /// The number of the last reliable command the player sent (`clc.reliableSequence`).
    var reliableSequence: Int32 = 0

    /// The number of the last of the player's commands the server acknowledged (`clc.reliableAcknowledge`).
    var reliableAcknowledge: Int32 = 0

    /// The level's checksum feed, from the game state (`clc.checksumFeed`).
    var checksumFeed: Int32 = 0

    /// The buttons the player's moves may hold; the rest of each drawn move's buttons are cleared.
    ///
    /// All of them by default, as id's harness draws them.
    var buttonMask: Int32 = -1

    /// The weapon every move asks for, in place of the drawn one; `nil`, as by default, keeps the drawn weapon.
    ///
    /// A drawn weapon changes with every move, so a player that asks for drawn weapons never stops switching.
    var weapon: UInt8?

    /// The angles every move holds, as 16-bit steps, in place of the drawn ones; `nil`, as by default, keeps the
    /// drawn angles.
    var angles: SIMD3<Int32>?

    /// Creates a player with a fresh channel and a challenge of 0, which the loopback needs.
    ///
    /// - Parameter port: The player's port identifier.
    init(port: UInt16) {
        channel = ClientChannel(version: .version68, port: port, challenge: 0)
    }

    /// Returns a connection request, as `CL_CheckForResend` sends it.
    ///
    /// - Parameters:
    ///   - userInfo: The player's settings.
    ///   - port: Its port identifier.
    /// - Returns: The packet.
    /// - Throws: `EngineError` when the settings are too long for an info string.
    static func connectionPacket(userInfo: String, port: UInt16) throws -> [UInt8] {
        let request = ConnectionRequest(
            userInfo: try InfoString(userInfo), version: NetworkProtocol.version68.rawValue, port: port, challenge: 0)
        return ConnectionlessMessage.connectionRequest(request).packet
    }

    /// Queues a reliable command, as `CL_AddReliableCommand` does.
    ///
    /// - Parameter text: The command.
    mutating func add(_ text: String) {
        reliableSequence &+= 1
        channel.sentCommands[reliableSequence] = text
    }

    /// Takes every command the player sent as received, so that the next one leaves a gap.
    mutating func loseCommands() { reliableAcknowledge = reliableSequence }

    /// Returns a packet as `CL_WritePacket` writes it: the acknowledgements, the commands the server hasn't
    /// acknowledged, then the moves.
    ///
    /// - Parameters:
    ///   - count: The number of moves, 0 for none.
    ///   - isDelta: Whether the player can take its next snapshot as a change.
    ///   - firstTime: The server time of the first move, in milliseconds.
    ///   - step: The milliseconds between moves.
    ///   - seed: The seed of the moves' numbers.
    /// - Returns: The packet.
    /// - Throws: `MessageError` when the message is too long.
    mutating func send(moves count: Int, isDelta: Bool, firstTime: Int32, step: Int32, seed: Int32) throws -> [UInt8] {
        var message = MessageWriter()
        message.write(serverID)
        message.write(serverMessageSequence)
        message.write(serverCommandSequence)
        var number = reliableAcknowledge &+ 1
        while number <= reliableSequence {
            message.write(ClientMessageKind.command.rawValue)
            message.write(number)
            message.write(channel.sentCommands[number])
            number &+= 1
        }
        if count >= 1 {
            message.write((isDelta ? ClientMessageKind.move : .moveWithoutDelta).rawValue)
            message.write(UInt8(count))
            let key = UserCommand.key(
                checksumFeed: checksumFeed, acknowledgedMessage: serverMessageSequence,
                lastServerCommand: channel.receivedCommands[serverCommandSequence])
            var random = QuakeRandom(seed: seed)
            var previous = UserCommand()
            for index in 0..<Int32(count) {
                var move = Self.drawMove(at: firstTime &+ index &* step, from: &random)
                move.buttons &= buttonMask
                if let weapon { move.weapon = weapon }
                if let angles { move.angles = angles }
                message.write(move, from: previous, key: key)
                previous = move
            }
        }
        return try channel.transmit(message).bytes
    }

    /// Takes a packet from the server on the channel, and reads its commands and any game state
    /// (`CL_Netchan_Process`, `CL_ParseServerMessage`).
    ///
    /// - Parameter packet: The packet.
    /// - Returns: The game state, when the packet completed one.
    /// - Throws: `MalformedDataError` when the message makes no sense.
    mutating func receive(_ packet: [UInt8]) throws -> GameState? {
        let arrival = channel.receive(packet)
        guard case .message(let body) = arrival.outcome, let header = arrival.header else { return nil }
        serverMessageSequence = header.sequence
        var message = MessageReader(body)
        reliableAcknowledge = try message.read()
        if reliableAcknowledge < reliableSequence &- Int32(ReliableCommands.capacity) {
            reliableAcknowledge = reliableSequence
        }
        var gameState: GameState?
        while true {
            let kind: UInt8 = (try? message.read()) ?? ServerMessageKind.end.rawValue
            if kind == ServerMessageKind.gameState.rawValue {
                gameState = try readGameState(&message)
            } else if kind == ServerMessageKind.command.rawValue {
                let sequence: Int32 = try message.read()
                let text = message.readText()
                if serverCommandSequence < sequence {
                    serverCommandSequence = sequence
                    channel.receivedCommands[sequence] = text
                }
            } else {
                return gameState
            }
        }
    }

    /// Reads a game state after its kind (`CL_ParseGamestate`).
    ///
    /// - Parameter message: The message.
    /// - Returns: What the player read.
    /// - Throws: `MalformedDataError` when the message makes no sense.
    private mutating func readGameState(_ message: inout MessageReader) throws -> GameState {
        serverCommandSequence = try message.read()
        var configurationStrings = 0
        var baselines = 0
        while true {
            let kind: UInt8 = try message.read()
            if kind == ServerMessageKind.end.rawValue { break }
            if kind == ServerMessageKind.configurationString.rawValue {
                let index: Int16 = try message.read()
                let text = message.readText(limit: .big)
                if index == 1, let id = try? InfoString(text, size: .big).value(forKey: "sv_serverid") {
                    serverID = id.integerPrefix
                }
                configurationStrings += 1
            } else if kind == ServerMessageKind.baseline.rawValue {
                let number = try message.readEntityNumber()
                _ = try message.readEntity(number: number, from: EntityState())
                baselines += 1
            } else {
                throw message.malformed("bad game state")
            }
        }
        let client: Int32 = try message.read()
        checksumFeed = try message.read()
        return GameState(
            commandSequence: serverCommandSequence, configurationStringCount: configurationStrings,
            baselineCount: baselines, client: client, checksumFeed: checksumFeed, serverID: serverID)
    }

    /// Returns a move drawn from id's random numbers: its angles, buttons, weapon and speeds.
    ///
    /// - Parameters:
    ///   - time: The move's server time.
    ///   - random: The numbers, which move on.
    /// - Returns: The move.
    static func drawMove(at time: Int32, from random: inout QuakeRandom) -> UserCommand {
        var move = UserCommand()
        move.serverTime = time
        move.angles = SIMD3(
            Int32(draw(65536, from: &random)), Int32(draw(65536, from: &random)), Int32(draw(65536, from: &random)))
        move.buttons = Int32(draw(256, from: &random))
        move.weapon = UInt8(draw(10, from: &random))
        move.forward = Int8(Int32(draw(255, from: &random)) - 127)
        move.right = Int8(Int32(draw(255, from: &random)) - 127)
        move.up = Int8(Int32(draw(255, from: &random)) - 127)
        return move
    }

    /// Returns a number from 0 to `count` − 1, as the harness's `Draw` does.
    ///
    /// - Parameters:
    ///   - count: How many numbers there are to choose from.
    ///   - random: The numbers, which move on.
    /// - Returns: The number.
    static func draw(_ count: UInt32, from random: inout QuakeRandom) -> UInt32 {
        (UInt32(bitPattern: random.next()) >> 16) % count
    }
}
