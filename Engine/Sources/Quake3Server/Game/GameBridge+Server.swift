// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The calls for the server: clients, configstrings, settings and the map's entity text (`SV_GameSystemCalls`).
extension GameBridge {
    /// Carries out a call for the server.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - machine: The module, which waits for the answer and which a drop calls again.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` for an error id's
    ///   engine reports.
    func performServerCall(
        _ call: GameImport, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .dropClient:
            let client = Int(arguments.integer(0, in: machine.memory))
            let reason = try arguments.string(1, in: machine.memory)
            if isClient(client) { try dropClient(client, reason: reason, in: &machine) }
        case .serverCommand:
            let client = Int(arguments.integer(0, in: machine.memory))
            let text = try arguments.string(1, in: machine.memory)
            if client == -1 {
                try sendServerCommand(text, in: &machine)
            } else if isClient(client) {
                try sendServerCommand(text, to: client, in: &machine)
            }
        case .setConfigurationString:
            let index = Int(arguments.integer(0, in: machine.memory))
            var text = ""
            if let address = arguments.optionalAddress(1, in: machine.memory) {
                text = try machine.memory.string(at: address)
            }
            try setConfigurationString(text, at: index, in: &machine)
        default: return try performClientCall(call, arguments, in: &machine.memory)
        }
        return 0
    }

    /// Carries out a call about configstrings, clients' settings and slots, or the map's text.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` for an error id's
    ///   engine reports.
    private func performClientCall(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .configurationString:
            let size = try bufferSize(arguments.count(2, in: memory), for: "SV_GetConfigstring")
            let text = try configurationString(at: Int(arguments.integer(0, in: memory)))
            try memory.writeString(text, at: try arguments.address(1, in: memory), capacity: size)
        case .userInfo:
            let size = try bufferSize(arguments.count(2, in: memory), for: "SV_GetUserinfo")
            let text = try userInfo(of: Int(arguments.integer(0, in: memory)))
            try memory.writeString(text, at: try arguments.address(1, in: memory), capacity: size)
        case .setUserInfo:
            let client = Int(arguments.integer(0, in: memory))
            let text = try arguments.optionalAddress(1, in: memory).map { address throws(VMError.Reason) in
                try memory.string(at: address)
            }
            try setUserInfo(text ?? "", of: client)
        case .serverInfo:
            let size = try bufferSize(arguments.count(1, in: memory), for: "SV_GetServerinfo")
            let text = serverInformation()
            try memory.writeString(text, at: try arguments.address(0, in: memory), capacity: size)
        case .allocateBotClient: return allocateBotClient(in: &memory).map { Int32($0) } ?? -1
        case .freeBotClient:
            try freeBotClient(Int(arguments.integer(0, in: memory)), in: &memory)
        case .userCommand:
            let command = try userCommand(of: Int(arguments.integer(0, in: memory)))
            try memory.writeBytes(command.bytes, at: try arguments.address(1, in: memory))
        case .entityToken:
            let word = entityToken()
            try memory.writeString(
                word ?? "", at: try arguments.address(0, in: memory), capacity: arguments.count(1, in: memory))
            return word == nil ? 0 : 1
        case .createDebugPolygon, .deleteDebugPolygon:
            // Without the bot library id's engine draws none and returns no handle.
            break
        default: break
        }
        return 0
    }

    /// Changes a configstring and tells the clients that have the game state (`SV_SetConfigstring`, `sv_init.c`).
    ///
    /// A client whose entity asks for no server information (`SVF_NOSERVERINFO`) doesn't get that configstring.
    ///
    /// - Parameters:
    ///   - text: The new text.
    ///   - index: The configstring's number.
    ///   - game: The game module, which a client dropped for too many commands is taken from.
    /// - Throws: `EngineError.drop` when no configstring has that number, and `EngineError` when the module fails.
    func setConfigurationString<Game: GameModule & ~Copyable>(
        _ text: String, at index: Int, in game: inout Game
    ) throws(EngineError) {
        guard 0..<ConfigurationStrings.count ~= index else {
            throw .drop("SV_SetConfigstring: bad index \(index)\n")
        }
        guard try configurationStrings.set(text, at: index), state == .game || isRestarting else { return }
        for client in clients.indices where clients[client].connection >= .primed {
            if index == ConfigurationStrings.serverInformation, isHidingServerInformation(client, in: game) {
                continue
            }
            for command in ConfigurationStrings.updateCommands(for: text, at: index) {
                try sendServerCommand(command, to: client, in: &game)
            }
        }
    }

    /// Returns `true` if a client's entity asks for no changes of the server information; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - game: The module's entities.
    /// - Returns: Whether the module has its entities and that one has `SVF_NOSERVERINFO`.
    private func isHidingServerInformation<Game: GameState & ~Copyable>(_ client: Int, in game: borrowing Game) -> Bool
    {
        guard let entity = try? game.entity(client, in: layout) else { return false }
        return game.flags(of: entity).contains(.noServerInformation)
    }

    /// Changes a client's settings and name (`SV_SetUserinfo`, `sv_init.c`).
    ///
    /// The name is read from the whole text, as id does, and the settings keep only its first 1,023 bytes.
    ///
    /// - Parameters:
    ///   - text: The settings as an info string.
    ///   - client: The client's number.
    /// - Throws: `EngineError.drop` when the number names no slot, or the text is 8,192 bytes or longer, too long to
    ///   look a key up in.
    func setUserInfo(_ text: String, of client: Int) throws(EngineError) {
        guard isClient(client) else { throw .drop("SV_SetUserinfo: bad index \(client)\n") }
        let bytes = text.gameBytes
        guard bytes.count < InfoString.Size.big.limit else { throw .drop("Info_ValueForKey: oversize infostring") }
        clients[client].userInfo = String(gameBytes: bytes.prefix(ServerClient.userInfoCapacity - 1))
        let name = try InfoString(text, size: .big).value(forKey: "name") ?? ""
        clients[client].name = String(gameBytes: name.gameBytes.prefix(ServerClient.nameCapacity - 1))
    }

    /// Gives a bot the first free slot (`SV_BotAllocateClient`, `sv_bot.c`).
    ///
    /// The bot's entity gets its number, as id writes it; a module that hasn't said where its entities are has
    /// none to write.
    ///
    /// - Parameter game: The module's entities.
    /// - Returns: The slot's number, or `nil` when every slot is in use.
    func allocateBotClient<Game: GameState & ~Copyable>(in game: inout Game) -> Int? {
        guard let client = clients.firstIndex(where: { $0.connection == .free }) else { return nil }
        setEntityNumber(of: client, in: &game)
        clients[client].hasEntity = true
        clients[client].connection = .active
        clients[client].lastPacketTime = time
        clients[client].address = .bot
        clients[client].rate = Self.botRate
        return client
    }

    /// Gives a bot's slot back, as the module asks (`SV_BotFreeClient`, `sv_bot.c`).
    ///
    /// - Parameters:
    ///   - client: The slot's number.
    ///   - game: The module's entities, where the entity of a slot that has one loses `SVF_BOT`.
    /// - Throws: `EngineError.drop` when the number names no slot.
    func freeBotClient<Game: GameState & ~Copyable>(_ client: Int, in game: inout Game) throws(EngineError) {
        guard isClient(client) else { throw .drop("SV_BotFreeClient: bad clientNum: \(client)") }
        releaseBotSlot(client, in: &game)
    }

    /// Gives a bot's slot back (`SV_BotFreeClient`, `sv_bot.c`).
    ///
    /// - Parameters:
    ///   - client: The slot's number, which must be in range.
    ///   - game: The module's entities, where the entity of a slot that has one loses `SVF_BOT`.
    func releaseBotSlot<Game: GameState & ~Copyable>(_ client: Int, in game: inout Game) {
        clients[client].connection = .free
        clients[client].name = ""
        guard clients[client].hasEntity, let entity = try? game.entity(client, in: layout) else { return }
        let flags = game.number(.flags, at: entity) & ~ServerEntityFlags.bot.rawValue
        game.setNumber(.flags, at: entity, to: flags)
    }

    /// Writes a client's number in its entity, as id does when the client enters the game (`ent->s.number`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - game: The module's entities. Nothing is written when a bytecode module hasn't said where they are.
    func setEntityNumber<Game: GameState & ~Copyable>(of client: Int, in game: inout Game) {
        guard let entity = try? game.entity(client, in: layout) else { return }
        game.setNumber(.number, at: entity, to: Int32(client))
    }

    /// Returns `true` if a number names one of the slots; otherwise, `false`.
    ///
    /// - Parameter client: The number.
    /// - Returns: Whether it is from 0 to `sv_maxclients` − 1.
    func isClient(_ client: Int) -> Bool { clients.indices.contains(client) }

    /// The rate a bot's slot gets, in bytes a second (`SV_BotAllocateClient`).
    private static let botRate: Int32 = 16384

    /// Checks the size of a buffer that text is copied into.
    ///
    /// - Parameters:
    ///   - size: The size in bytes.
    ///   - name: The id function whose error to report.
    /// - Returns: The size.
    /// - Throws: `EngineError.drop` when it is below 1.
    private func bufferSize(_ size: Int, for name: String) throws(EngineError) -> Int {
        guard size >= 1 else { throw .drop("\(name): bufferSize == \(size)") }
        return size
    }
}

extension UserCommand {
    /// The command as `usercmd_t` lays it out: the time, the three angles, the buttons, then the weapon and the
    /// three moves as single bytes.
    var bytes: [UInt8] {
        var writer = ByteWriter()
        writer.write(serverTime)
        writer.write(angles.x)
        writer.write(angles.y)
        writer.write(angles.z)
        writer.write(buttons)
        writer.write(weapon)
        writer.write(forward)
        writer.write(right)
        writer.write(up)
        return writer.bytes
    }
}
