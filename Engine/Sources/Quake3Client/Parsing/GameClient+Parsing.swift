// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking

/// Reading what the server sends (`cl_parse.c`).
///
/// A message from the server, or one read from a demo, holds the last command the server has seen, then any
/// number of parts: commands, a game state, a snapshot or a piece of a download, and an end marker. The parts
/// change the level (``ClientLevel``) and the connection (``ClientConnection``); every ring of the level is
/// reached through its mask, so a message can't write outside it.
extension GameClient {
    /// The number of an entity that ends a list, or that was removed (`MAX_GENTITIES - 1`).
    static let endOfEntities: Int32 = 1023

    /// The number that stands for no more entities in the old snapshot.
    private static let noEntity: Int32 = 99_999

    /// Reads a message from the server (`CL_ParseServerMessage`).
    ///
    /// The reader throws where id's reads on past the end of the message. Such a message stops the level with
    /// id's message for reading past the end (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameter bytes: The message, after the channel's header.
    /// - Throws: `EngineError` when the message is damaged or a part of it stops the level.
    func parseServerMessage(_ bytes: [UInt8]) throws(EngineError) {
        let showNet = variables.integer("cl_shownet")
        if showNet == 1 {
            print("\(bytes.count) ")
        } else if showNet >= 2 {
            print("------------------\n")
        }
        var message = MessageReader(bytes, mode: .bits)
        do {
            connection.reliableAcknowledge = try message.read()
            if connection.reliableAcknowledge < connection.reliableSequence &- Int32(ReliableCommands.capacity) {
                connection.reliableAcknowledge = connection.reliableSequence
            }
            while true {
                let kind: UInt8 = try message.read()
                guard kind != ServerMessageKind.end.rawValue else { break }
                switch ServerMessageKind(rawValue: kind) {
                case .nothing: break
                case .command: parseCommand(&message)
                case .gameState: try parseGameState(&message)
                case .snapshot: try parseSnapshot(&message)
                case .download: try parseDownload(&message)
                default: throw EngineError.drop("CL_ParseServerMessage: Illegible server message\n")
                }
            }
        } catch let error as EngineError {
            throw error
        } catch {
            throw .drop("CL_ParseServerMessage: read past end of server message")
        }
    }

    /// Keeps a command from the server until the cgame asks for it (`CL_ParseCommandString`).
    ///
    /// - Parameter message: The message, at the command's sequence number.
    private func parseCommand(_ message: inout MessageReader) {
        let sequence: Int32 = (try? message.read()) ?? -1
        let text = message.readText()
        guard connection.serverCommandSequence < sequence else { return }
        connection.serverCommandSequence = sequence
        connection.serverCommands[sequence] = text
    }

    /// Reads the game state, which starts a level (`CL_ParseGamestate`).
    ///
    /// - Parameter message: The message, at the server command sequence.
    /// - Throws: `EngineError` when the state is damaged or the level can't start; `MalformedDataError` when the
    ///   message ends first.
    private func parseGameState(_ message: inout MessageReader) throws {
        closeConsole()
        connection.connectPacketCount = 0
        clearLevel()
        connection.serverCommandSequence = try message.read()
        while true {
            let kind: UInt8 = try message.read()
            if kind == ServerMessageKind.end.rawValue { break }
            switch ServerMessageKind(rawValue: kind) {
            case .configurationString:
                let index = Int(try message.read() as Int16)
                guard index >= 0, index < GameStateText.count else {
                    throw EngineError.drop("configstring > MAX_CONFIGSTRINGS")
                }
                try level.gameState.append(index, message.readText(limit: .big))
            case .baseline:
                let number = try message.read(width: 10)
                guard number >= 0, number < Int32(EntityState.maximumCount) else {
                    throw EngineError.drop("Baseline number out of range: \(number)")
                }
                level.baselines[Int(number)] =
                    try message.readEntity(number: number, from: EntityState()) ?? Self.removedEntity
            default: throw EngineError.drop("CL_ParseGamestate: bad command byte")
            }
        }
        connection.clientNumber = try message.read()
        connection.checksumFeed = try message.read()
        try systemInformationChanged()
        try restartFilesIfNeeded()
        try startDownloads()
        try variables.set("cl_paused", to: "0")
    }

    /// The state id's delta reading leaves for an entity that was removed: zeros, numbered 1023.
    static var removedEntity: EntityState {
        var entity = EntityState()
        entity.number = endOfEntities
        return entity
    }

    /// Reads a snapshot, and keeps it when its delta is good (`CL_ParseSnapshot`).
    ///
    /// A snapshot whose delta frame is gone is read all the same, from what the ring holds, so that its entities
    /// still use up places in the ring, as id's do; it changes nothing else.
    ///
    /// - Parameter message: The message, at the server's time.
    /// - Throws: `MalformedDataError` when the message ends first or is damaged.
    private func parseSnapshot(_ message: inout MessageReader) throws {
        var snapshot = ClientSnapshot()
        snapshot.serverCommandNumber = connection.serverCommandSequence
        snapshot.serverTime = try message.read()
        snapshot.messageNumber = connection.serverMessageSequence
        let delta = Int32(try message.read() as UInt8)
        snapshot.deltaNumber = delta == 0 ? -1 : snapshot.messageNumber &- delta
        snapshot.flags = Int32(try message.read() as UInt8)
        var old: ClientSnapshot?
        if snapshot.deltaNumber <= 0 {
            snapshot.isValid = true
            connection.isDemoWaiting = false
        } else {
            let previous = level.snapshots[Int(snapshot.deltaNumber) & ClientLevel.snapshotMask]
            old = previous
            if !previous.isValid {
                print("Delta from invalid frame (not supposed to happen!).\n")
            } else if previous.messageNumber != snapshot.deltaNumber {
                print("Delta frame too old.\n")
            } else if level.parsedEntityNumber &- previous.firstEntity > Int32(ClientLevel.parsedEntityCount - 128) {
                print("Delta parseEntitiesNum too old.\n")
            } else {
                snapshot.isValid = true
            }
        }
        let length = Int(try message.read() as UInt8)
        let mask = try message.readBytes(length)
        for (index, byte) in mask.prefix(snapshot.areaMask.count).enumerated() { snapshot.areaMask[index] = byte }
        snapshot.player = try message.readPlayer(from: old?.player ?? PlayerState())
        try parseEntities(&message, from: old, into: &snapshot)
        guard snapshot.isValid else { return }
        keep(snapshot)
    }

    /// Makes a good snapshot the latest, and works out the ping from the packet it answers.
    ///
    /// - Parameter snapshot: The snapshot.
    private func keep(_ snapshot: ClientSnapshot) {
        var first = level.snapshot.messageNumber &+ 1
        if snapshot.messageNumber &- first >= Int32(ClientLevel.snapshotCount) {
            first = snapshot.messageNumber &- Int32(ClientLevel.snapshotCount - 1)
        }
        while first < snapshot.messageNumber {
            level.snapshots[Int(first) & ClientLevel.snapshotMask].isValid = false
            first &+= 1
        }
        level.snapshot = snapshot
        level.snapshot.ping = 999
        let outgoing = connection.channel?.channel.outgoingSequence ?? 0
        for index in 0..<Int32(ClientLevel.snapshotCount) {
            let packet = level.sentPackets[Int(outgoing &- 1 &- index) & ClientLevel.snapshotMask]
            if level.snapshot.player.commandTime >= packet.serverTime {
                level.snapshot.ping = realTime &- packet.realTime
                break
            }
        }
        level.snapshots[Int(level.snapshot.messageNumber) & ClientLevel.snapshotMask] = level.snapshot
        if variables.integer("cl_shownet") == 3 {
            print(
                "   snapshot:\(level.snapshot.messageNumber)  delta:\(level.snapshot.deltaNumber)"
                    + "  ping:\(level.snapshot.ping)\n")
        }
        level.hasNewSnapshots = true
    }

    /// Reads a snapshot's entities as changes to those of the old snapshot or the baselines
    /// (`CL_ParsePacketEntities`).
    ///
    /// - Parameters:
    ///   - message: The message, at the first entity's number.
    ///   - old: The snapshot the changes are from, or `nil` for the baselines alone.
    ///   - snapshot: The new snapshot, whose entity count grows.
    /// - Throws: `MalformedDataError` when the message ends first or is damaged.
    private func parseEntities(
        _ message: inout MessageReader, from old: ClientSnapshot?, into snapshot: inout ClientSnapshot
    ) throws {
        snapshot.firstEntity = level.parsedEntityNumber
        snapshot.numberOfEntities = 0
        var oldIndex: Int32 = 0
        var oldState = EntityState()
        var oldNumber = Self.noEntity
        func nextOld() {
            guard let old, oldIndex < old.numberOfEntities else {
                oldNumber = Self.noEntity
                return
            }
            oldState = level.parsedEntity(old.firstEntity &+ oldIndex)
            oldNumber = oldState.number
        }
        nextOld()
        while true {
            let number = try message.readEntityNumber()
            if number == Self.endOfEntities { break }
            while oldNumber < number {
                add(oldState, to: &snapshot)
                oldIndex += 1
                nextOld()
            }
            if oldNumber == number {
                add(try message.readEntity(number: number, from: oldState), to: &snapshot)
                oldIndex += 1
                nextOld()
                continue
            }
            if oldNumber > number {
                add(try message.readEntity(number: number, from: level.baselines[Int(number)]), to: &snapshot)
            }
        }
        while oldNumber != Self.noEntity {
            add(oldState, to: &snapshot)
            oldIndex += 1
            nextOld()
        }
    }

    /// Puts an entity in the next place of the ring, unless it was removed (`CL_DeltaEntity`).
    ///
    /// A removed entity still overwrites the place, which the next entity takes.
    ///
    /// - Parameters:
    ///   - entity: The entity, or `nil` when it was removed.
    ///   - snapshot: The snapshot it belongs to.
    private func add(_ entity: EntityState?, to snapshot: inout ClientSnapshot) {
        let place = Int(level.parsedEntityNumber) & (ClientLevel.parsedEntityCount - 1)
        level.parsedEntities[place] = entity ?? Self.removedEntity
        guard entity != nil else { return }
        level.parsedEntityNumber &+= 1
        snapshot.numberOfEntities += 1
    }

    /// Forgets the level, before a game state (`CL_ClearState`).
    func clearLevel() { level = ClientLevel() }

    /// Reads the server's system information after it changed (`CL_SystemInfoChanged`).
    ///
    /// When a demo plays only the server's identity is read; otherwise the server's variables are set here, its
    /// archives limit the files, and `sv_cheats 0` turns cheats off.
    ///
    /// - Throws: `EngineError` when a variable can't be set or the files can't be opened again.
    func systemInformationChanged() throws(EngineError) {
        let text = level.gameState.string(at: ConfigurationIndex.systemInformation)
        let information = try InfoString(text, size: .big)
        level.serverID = (information.value(forKey: "sv_serverid") ?? "").integerPrefix
        if connection.isPlayingDemo { return }
        if (information.value(forKey: "sv_cheats") ?? "").integerPrefix == 0 { variables.resetCheats() }
        try files.allowOnlyArchives(withChecksums: (information.value(forKey: "sv_paks") ?? ""))
        setReferencedArchives(
            checksums: (information.value(forKey: "sv_referencedPaks") ?? ""),
            names: (information.value(forKey: "sv_referencedPakNames") ?? ""))
        var isGameSet = false
        for (key, value) in information.pairs {
            guard !key.isEmpty else { break }
            if key.matchesIgnoringCase("fs_game") { isGameSet = true }
            try variables.set(key, to: value)
        }
        if !isGameSet, !variables.string("fs_game").isEmpty { try variables.set("fs_game", to: "") }
        shell.printVariableNotices()
        isConnectedToPureServer = variables.number("sv_pure") != 0
    }
}
