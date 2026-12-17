// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`: `BOTLIB_PC_ADD_GLOBAL_DEFINE`, `BOTLIB_PC_LOAD_SOURCE`,
// `BOTLIB_PC_FREE_SOURCE`, `BOTLIB_PC_READ_TOKEN`, `BOTLIB_PC_SOURCE_FILE_AND_LINE`), botlib/l_precomp.c
// (`PC_LoadSourceHandle`, `PC_FreeSourceHandle`, `PC_ReadTokenHandle`, `PC_SourceFileAndLine`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameBridge {
    /// The size in bytes of the text of a module's `pc_token_t` (`MAX_TOKENLENGTH`, `botlib.h`).
    static let scriptTokenTextSize = 1024

    /// Answers one of the game module's calls of the bot library's script precompiler.
    ///
    /// The calls reach the library's own precompiler (``BotLibrary/precompiler``), its handles and global
    /// definitions, as id's do; what it reports is printed through the library's world.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: A source's handle for a load; 1 or 0 for the others' success.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performScriptCall(_ call: BotScriptCall, _ words: BotCallArguments, in machine: inout VirtualMachine)
        throws -> Int32
    {
        switch call {
        case .addGlobalDefine, .loadSource:
            let text = try words.string(1, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                defer { Self.flushScriptMessages(&library, world: world) }
                if call == .loadSource { return library.precompiler.loadSourceHandle(text) }
                return library.precompiler.addGlobalDefine(text) ? 1 : 0
            }
        case .freeSource:
            let handle = try words.integer(1, in: machine.memory)
            return bots.library.precompiler.freeSourceHandle(handle) ? 1 : 0
        case .readToken:
            let handle = try words.integer(1, in: machine.memory)
            let address = try words.address(2, in: machine.memory)
            let read = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                defer { Self.flushScriptMessages(&library, world: world) }
                return library.precompiler.readToken(handle: handle)
            }
            guard let (isRead, token) = read else { return 0 }
            let values = [
                token.kind.rawValue, token.subtype, token.integerValue, Int32(bitPattern: token.floatValue.bitPattern),
            ]
            let text = token.text.gameBytes.prefix(Self.scriptTokenTextSize - 1)
            try machine.memory.writeBytes(values.flatMap(Self.bytes(of:)) + text + [0], at: address)
            return isRead ? 1 : 0
        case .sourceFileAndLine:
            let handle = try words.integer(1, in: machine.memory)
            let (nameAddress, lineAddress) = (
                try words.address(2, in: machine.memory), try words.address(3, in: machine.memory)
            )
            guard let (name, line) = bots.library.precompiler.sourceFileAndLine(handle: handle) else { return 0 }
            try machine.memory.writeBytes(name.gameBytes + [0], at: nameAddress)
            try machine.memory.writeBytes(Self.bytes(of: line), at: lineAddress)
            return 1
        }
    }

    /// Prints what the precompiler reported through the library's world.
    ///
    /// - Parameters:
    ///   - library: The bot library.
    ///   - world: The library's world.
    private static func flushScriptMessages(_ library: inout BotLibrary, world: some BotLibraryImport) {
        for message in library.precompiler.takeMessages() { world.print(message.kind, message.text) }
    }
}
