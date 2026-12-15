// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Networking
import Quake3VM

extension GameClient {
    /// The size of the cgame's `snapshot_t`: the header, 256 entities, then two numbers.
    static let snapshotSize = 53_772

    /// Where the entities start in a `snapshot_t`.
    static let snapshotEntitiesOffset = 516

    /// Where the server command sequence is in a `snapshot_t`.
    static let snapshotSequenceOffset = 53_768

    /// The most entities a cgame snapshot holds (`MAX_ENTITIES_IN_SNAPSHOT`).
    static let snapshotEntityLimit: Int32 = 256

    /// The longest big configuration string (`BIG_INFO_STRING`).
    static let bigInformationSize = 8192

    /// Answers the cgame's calls that read the client's state (`cl_cgame.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    func performStateCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .rendererConfiguration:
            try memory.writeBytes(configuration.words, at: try arguments.address(0, in: memory))
        case .gameState: try memory.writeBytes(level.gameState.layoutBytes, at: try arguments.address(0, in: memory))
        case .currentSnapshotNumber:
            try memory.writeBytes(
                level.snapshot.messageNumber.littleEndianBytes, at: try arguments.address(0, in: memory))
            try memory.writeBytes(level.snapshot.serverTime.littleEndianBytes, at: try arguments.address(1, in: memory))
        case .snapshot:
            return try writeSnapshot(
                arguments.integer(0, in: memory), at: try arguments.address(1, in: memory), in: &memory)
        case .serverCommand: return try takeServerCommand(arguments.integer(0, in: memory)) ? 1 : 0
        case .currentCommandNumber: return level.commandNumber
        case .userCommand:
            let number = arguments.integer(0, in: memory)
            guard number <= level.commandNumber else {
                throw EngineError.drop("CL_GetUserCmd: \(number) >= \(level.commandNumber)")
            }
            guard number > level.commandNumber &- Int32(ClientLevel.commandCount) else { return 0 }
            let command = level.commands[Int(number) & ClientLevel.commandMask]
            try memory.writeBytes(command.layoutBytes, at: try arguments.address(1, in: memory))
            return 1
        case .setUserCommandValue:
            level.cgameCommandValue = arguments.integer(0, in: memory)
            level.cgameSensitivity = arguments.float(1, in: memory)
        default: break
        }
        return 0
    }

    /// Copies a snapshot into the cgame's memory (`CL_GetSnapshot`, `cl_cgame.c`).
    ///
    /// - Parameters:
    ///   - number: The snapshot's message number.
    ///   - address: Where the `snapshot_t` goes.
    ///   - memory: The cgame's memory.
    /// - Returns: 1 when the snapshot is still kept and valid, with its entities; otherwise 0.
    /// - Throws: `EngineError.drop(_:)` for a snapshot not yet received; `VMError.Reason` for an address outside
    ///   the memory.
    private func writeSnapshot(_ number: Int32, at address: VMAddress, in memory: inout VMMemory) throws -> Int32 {
        guard number <= level.snapshot.messageNumber else {
            throw EngineError.drop("CL_GetSnapshot: snapshotNumber > cl.snapshot.messageNum")
        }
        guard level.snapshot.messageNumber &- number < Int32(ClientLevel.snapshotCount) else { return 0 }
        let snapshot = level.snapshots[Int(number) & ClientLevel.snapshotMask]
        guard snapshot.isValid,
            level.parsedEntityNumber &- snapshot.firstEntity < Int32(ClientLevel.parsedEntityCount)
        else { return 0 }
        try memory.withSpan(at: address, count: Self.snapshotSize) { _ in }
        var count = snapshot.numberOfEntities
        if count > Self.snapshotEntityLimit {
            printDeveloper("CL_GetSnapshot: truncated \(count) entities to \(Self.snapshotEntityLimit)\n")
            count = Self.snapshotEntityLimit
        }
        var header: [UInt8] = []
        header += snapshot.flags.littleEndianBytes
        header += snapshot.ping.littleEndianBytes
        header += snapshot.serverTime.littleEndianBytes
        header += snapshot.areaMask
        header += snapshot.player.layoutBytes
        header += count.littleEndianBytes
        for index in 0..<count { header += level.parsedEntity(snapshot.firstEntity &+ index).layoutBytes }
        try memory.writeBytes(header, at: address)
        try memory.writeBytes(
            snapshot.serverCommandNumber.littleEndianBytes, at: address.advanced(by: Self.snapshotSequenceOffset))
        return 1
    }

    /// Makes a server command the current command for the cgame to read (`CL_GetServerCommand`, `cl_cgame.c`).
    ///
    /// Some commands are the client's: `disconnect` ends the connection, the `bcs` pieces build a big
    /// configuration string, `cs` changes one, `map_restart` clears the notify lines and the commands, and
    /// `clientLevelShot` asks for a screenshot when the server runs here.
    ///
    /// - Parameter number: The command's sequence number.
    /// - Returns: `true` when the cgame should run the command; otherwise, `false`.
    /// - Throws: `EngineError` for a lost or missing command, a disconnection, or a damaged configuration string.
    func takeServerCommand(_ number: Int32) throws(EngineError) -> Bool {
        if number <= connection.serverCommandSequence &- Int32(ReliableCommands.capacity) {
            if connection.isPlayingDemo { return false }
            throw .drop("CL_GetServerCommand: a reliable command was cycled out")
        }
        guard number <= connection.serverCommandSequence else {
            throw .drop("CL_GetServerCommand: requested a command not received")
        }
        var text = connection.serverCommands[number]
        connection.lastExecutedServerCommand = number
        printDeveloper("serverCommand: \(number) : \(text)\n")
        while true {
            arguments = CommandArguments(tokenizing: text)
            switch arguments[0] {
            case "disconnect":
                throw .serverDisconnect(
                    arguments.count >= 2 ? "Server Disconnected - \(arguments[1])" : "Server disconnected\n")
            case "bcs0":
                bigConfigurationString = String(
                    gameBytes: "cs \(arguments[1]) \"\(arguments[2])".gameBytes.prefix(Self.bigInformationSize - 1))
                return false
            case "bcs1":
                guard bigConfigurationString.gameBytes.count + arguments[2].gameBytes.count < Self.bigInformationSize
                else { throw .drop("bcs exceeded BIG_INFO_STRING") }
                bigConfigurationString += arguments[2]
                return false
            case "bcs2":
                guard
                    bigConfigurationString.gameBytes.count + arguments[2].gameBytes.count + 1 < Self.bigInformationSize
                else { throw .drop("bcs exceeded BIG_INFO_STRING") }
                bigConfigurationString += arguments[2] + "\""
                text = bigConfigurationString
                continue
            case "cs":
                try changeConfigurationString()
                arguments = CommandArguments(tokenizing: text)
                return true
            case "map_restart":
                console.clearNotify()
                level.commands = [UserCommand](repeating: UserCommand(), count: ClientLevel.commandCount)
                return true
            case "clientLevelShot":
                guard isServerRunning else { return false }
                closeConsole()
                shell.addCommandText("wait ; wait ; wait ; wait ; screenshot levelshot\n")
                return true
            default: return true
            }
        }
    }

    /// Changes the configuration string that the current `cs` command names (`CL_ConfigstringModified`,
    /// `cl_cgame.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when the number is out of range or the strings don't fit.
    func changeConfigurationString() throws(EngineError) {
        let index = Int(arguments[1].integerPrefix)
        guard index >= 0, index < GameStateText.count else { throw .drop("configstring > MAX_CONFIGSTRINGS") }
        guard try level.gameState.set(index, to: arguments.joined(from: 2)) else { return }
        if index == ConfigurationIndex.systemInformation { try systemInformationChanged() }
    }

    /// Adds a command that the cgame runs, which the client then forwards to it (`CL_AddCgameCommand`).
    ///
    /// - Parameter name: The command's name.
    func addClientGameCommand(_ name: String) { commands.addPlaceholder(name) }

    /// Queues a reliable command for the server (`CL_AddReliableCommand`, `cl_main.c`).
    ///
    /// - Parameter text: The command.
    /// - Throws: `EngineError.drop(_:)` when the server hasn't acknowledged the last 64 commands.
    func addReliableCommand(_ text: String) throws(EngineError) {
        guard connection.reliableSequence &- connection.reliableAcknowledge <= Int32(ReliableCommands.capacity) else {
            throw .drop("Client command overflow")
        }
        connection.reliableSequence &+= 1
        connection.reliableCommands[connection.reliableSequence] = text
    }
}

/// The numbers of the configuration strings the client reads itself (`CS_SERVERINFO` and others, `q_shared.h`).
///
/// ```swift
/// let information = level.gameState.string(at: ConfigurationIndex.serverInformation)
/// ```
enum ConfigurationIndex {
    /// The server's information string.
    static let serverInformation = 0

    /// The system information string: the server's identity and the variables it sets on clients.
    static let systemInformation = 1
}
