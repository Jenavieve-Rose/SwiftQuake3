// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`BOTLIB_SETUP` to `BOTLIB_USER_COMMAND`), server/sv_bot.c

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking
import Quake3VM

/// The bot library's own calls: setup, variables, frames, and the server's bot clients.
extension GameBridge {
    /// Carries out one of the bot library's own calls.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: Its words.
    ///   - machine: The module, which waits for the answer and which the library's import reaches.
    /// - Returns: The answer: a `BLERR_*` status for the library's calls.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports or a part that isn't ported yet.
    func performCoreCall(
        _ call: BotCoreCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .setUp:
            return try setUpBotLibrary(in: &machine)
        case .shutDown:
            return try shutDownBotLibrary(in: &machine)
        case .setVariable:
            let name = try words.string(1, in: machine.memory)
            return setBotLibraryVariable(name, to: try words.string(2, in: machine.memory))
        case .variable:
            let name = try words.string(1, in: machine.memory)
            let buffer = try words.address(2, in: machine.memory)
            let size = Int(try words.integer(3, in: machine.memory))
            // `strncpy` of size − 1 bytes, then a zero at the end, writes the whole buffer as `Q_strncpyz` does.
            let text = botLibraryVariable(name, capacity: size)
            try machine.memory.writeString(text, at: buffer, capacity: max(size, 0))
            return BotLibraryStatus.noError.rawValue
        case .startFrame:
            let time = try words.float(1, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                try library.startFrame(time: time, world: world).rawValue
            }
        case .loadMap:
            let name = try words.string(1, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                try library.loadMap(name, world: world).rawValue
            }
        case .updateEntity:
            let entity = try words.integer(1, in: machine.memory)
            // The game passes no state for an entity that isn't in use (`BotAIStartFrame`, `ai_main.c`).
            let state = try words.optionalAddress(2, in: machine.memory).map { (address) throws(VMError.Reason) in
                try BotStructureBytes(at: address, count: BotMemoryLayout.EntityState.size, in: machine.memory)
                    .entityState
            }
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.updateEntity(entity, state: state, world: world).rawValue
            }
        case .test:
            // The release library's test reads none of its four arguments.
            return bots.library.test()
        case .snapshotEntity:
            let client = Int(try words.integer(1, in: machine.memory))
            return botSnapshotEntity(of: client, at: Int(try words.integer(2, in: machine.memory)))
        case .consoleMessage:
            return try consoleMessageCall(words, in: &machine.memory)
        case .userCommand:
            let client = Int(try words.integer(1, in: machine.memory))
            let command = try Self.userCommand(at: try words.address(2, in: machine.memory), in: machine.memory)
            try botUserCommand(command, of: client, in: &machine)
            return 0
        }
    }

    /// Copies the next command the server sent a bot into the module's buffer (`SV_BotGetConsoleMessage`).
    ///
    /// - Parameters:
    ///   - words: The call's words: the client, the buffer and its size.
    ///   - memory: The module's memory.
    /// - Returns: 1 when a command was copied; otherwise, 0.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.fatal` for a size below 1.
    private func consoleMessageCall(_ words: BotCallArguments, in memory: inout VMMemory) throws -> Int32 {
        let client = Int(try words.integer(1, in: memory))
        let buffer = try words.address(2, in: memory)
        let size = Int(try words.integer(3, in: memory))
        guard let text = try botConsoleMessage(of: client, capacity: size) else { return 0 }
        try memory.writeString(text, at: buffer, capacity: size)
        return 1
    }

    /// Reads a move from the module's memory (`usercmd_t`).
    ///
    /// - Parameters:
    ///   - address: Where it starts.
    ///   - memory: The module's memory.
    /// - Returns: The move.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    static func userCommand(
        at address: VMAddress, in memory: borrowing VMMemory
    ) throws(VMError.Reason) -> UserCommand {
        typealias Layout = BotMemoryLayout.UserCommand
        let bytes = try memory.readBytes(at: address, count: Layout.size)
        // The little-endian integer at an offset of the move.
        func integer(_ offset: Int) -> Int32 {
            (0..<4).reduce(0) { $0 | Int32(bytes[offset + $1]) << (8 * $1) }
        }
        var command = UserCommand()
        command.serverTime = integer(Layout.serverTime)
        command.angles = SIMD3(integer(Layout.angles), integer(Layout.angles + 4), integer(Layout.angles + 8))
        command.buttons = integer(Layout.buttons)
        command.weapon = bytes[Layout.weapon]
        command.forward = Int8(bitPattern: bytes[Layout.forward])
        command.right = Int8(bitPattern: bytes[Layout.right])
        command.up = Int8(bitPattern: bytes[Layout.up])
        return command
    }
}
