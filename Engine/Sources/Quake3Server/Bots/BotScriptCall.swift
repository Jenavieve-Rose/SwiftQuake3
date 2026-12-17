// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_PC_*`), server/sv_game.c

/// The bot library's precompiler calls from the game module: definitions and scripts (`BOTLIB_PC_*`,
/// `g_public.h`).
///
/// The raw value is the system call's number. The precompiler is chunk 14.1's (`l_precomp.c`); until the bridge
/// reaches it, each call ends the game's call with a drop naming that chunk.
///
/// ```swift
/// BotScriptCall.readToken.signature  // "ia"
/// ```
enum BotScriptCall: Int32, CaseIterable, Sendable {
    /// Adds a definition every script sees (`BOTLIB_PC_ADD_GLOBAL_DEFINE`): the text of the definition.
    case addGlobalDefine = 204

    /// Opens a script (`BOTLIB_PC_LOAD_SOURCE`): the file's name.
    case loadSource = 578

    /// Closes a script (`BOTLIB_PC_FREE_SOURCE`): the handle.
    case freeSource = 579

    /// Reads a script's next token (`BOTLIB_PC_READ_TOKEN`): the handle and the `pc_token_t`.
    case readToken = 580

    /// Gives where a script is (`BOTLIB_PC_SOURCE_FILE_AND_LINE`): the handle, the name's buffer and the line.
    case sourceFileAndLine = 581

    /// The kinds of the call's argument words in order, as `SV_GameSystemCalls` (`sv_game.c`) reads them: `i` for
    /// `args[n]`, `f` for `VMF(n)` and `a` for `VMA(n)`.
    var signature: String {
        switch self {
        case .addGlobalDefine, .loadSource: "a"
        case .freeSource: "i"
        case .readToken: "ia"
        case .sourceFileAndLine: "iaa"
        }
    }
}
