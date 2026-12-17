// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_ui.c` and `cl_cgame.c` (their `PC_` system
// calls) and `code/botlib/l_precomp.c` (`PC_ReadTokenHandle`, `PC_SourceFileAndLine`).
import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The size in bytes of the text of a module's `pc_token_t` (`MAX_TOKENLENGTH`, `botlib.h`).
    static let moduleTokenTextSize = 1024

    /// Answers a module's call of the script precompiler (`PC_` system calls of `CL_UISystemCalls` and
    /// `CL_CgameSystemCalls`).
    ///
    /// In id's engine these calls reach the bot library the server also uses; here the client has a precompiler
    /// of its own (``precompiler``), with its own handles and global defines, because the client and the server
    /// run apart (`Reference/DIFFERENCES.md`). What the precompiler reports is printed with id's prefixes.
    ///
    /// - Parameters:
    ///   - call: The call: 0 add a global define, 1 load a source, 2 free it, 3 read a token, 4 the source's file and
    ///     line, counted from the module's add-a-global-define call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The handle for a load, 1 or 0 for the others' success.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    func performScriptCall(_ call: Int, _ arguments: SystemCallArguments, in memory: inout VMMemory) throws -> Int32 {
        defer {
            for message in precompiler.takeMessages() { print(message.consoleText) }
        }
        switch call {
        case 0: return precompiler.addGlobalDefine(try arguments.string(0, in: memory)) ? 1 : 0
        case 1: return precompiler.loadSourceHandle(try arguments.string(0, in: memory))
        case 2: return precompiler.freeSourceHandle(arguments.integer(0, in: memory)) ? 1 : 0
        case 3:
            guard let (isRead, token) = precompiler.readToken(handle: arguments.integer(0, in: memory)) else {
                return 0
            }
            try writeToken(token, at: try arguments.address(1, in: memory), in: &memory)
            return isRead ? 1 : 0
        case 4:
            guard let (name, line) = precompiler.sourceFileAndLine(handle: arguments.integer(0, in: memory)) else {
                return 0
            }
            try memory.writeBytes(name.gameBytes + [0], at: try arguments.address(1, in: memory))
            try memory.writeBytes(line.littleEndianBytes, at: try arguments.address(2, in: memory))
            return 1
        default: return 0
        }
    }

    /// Writes a token into a module's `pc_token_t`: its kind, subtype, whole value, floating-point value, and its
    /// text with a zero after it, as `strcpy` leaves it.
    ///
    /// - Parameters:
    ///   - token: The token.
    ///   - address: The structure.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason` when the structure isn't inside the memory.
    private func writeToken(_ token: PrecompilerToken, at address: VMAddress, in memory: inout VMMemory) throws {
        let values = [
            token.kind.rawValue, token.subtype, token.integerValue, Int32(bitPattern: token.floatValue.bitPattern),
        ]
        let text = token.text.gameBytes.prefix(Self.moduleTokenTextSize - 1)
        try memory.writeBytes(values.flatMap(\.littleEndianBytes) + text + [0], at: address)
    }
}
