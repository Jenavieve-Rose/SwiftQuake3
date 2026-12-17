// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_*` 200 to 211), server/sv_game.c

/// The bot library's own calls from the game module: setup, variables, frames, and the server's bot clients
/// (`BOTLIB_SETUP` to `BOTLIB_USER_COMMAND`, `g_public.h`).
///
/// The raw value is the system call's number. ``GameBridge`` answers each in
/// ``GameBridge/performCoreCall(_:_:in:)``, reading the arguments ``signature`` names; the precompiler's call 204
/// is in ``BotScriptCall``.
///
/// ```swift
/// if let call = BotCoreCall(rawValue: 200) { _ = call.signature }  // ""
/// ```
enum BotCoreCall: Int32, CaseIterable, Sendable {
    /// Sets the library up, when bots are on (`BOTLIB_SETUP`).
    case setUp = 200

    /// Shuts the library down (`BOTLIB_SHUTDOWN`).
    case shutDown = 201

    /// Sets one of the library's variables (`BOTLIB_LIBVAR_SET`): the name and the value.
    case setVariable = 202

    /// Reads one of the library's variables (`BOTLIB_LIBVAR_GET`): the name, the buffer and its size.
    case variable = 203

    /// Starts the library's frame (`BOTLIB_START_FRAME`): the time in seconds.
    case startFrame = 205

    /// Loads a map's areas for the bots (`BOTLIB_LOAD_MAP`): the map's name.
    case loadMap = 206

    /// Gives the library an entity's state (`BOTLIB_UPDATENTITY`): the number and the `bot_entitystate_t`.
    case updateEntity = 207

    /// Runs the library's debugging test (`BOTLIB_TEST`): a number, then three vectors.
    case test = 208

    /// Gives the number of an entity in a bot's last snapshot (`BOTLIB_GET_SNAPSHOT_ENTITY`): the client and the index.
    case snapshotEntity = 209

    /// Gives a bot the next command the server sent it (`BOTLIB_GET_CONSOLE_MESSAGE`): the client, the buffer and its
    /// size.
    case consoleMessage = 210

    /// Runs a bot's move (`BOTLIB_USER_COMMAND`): the client and the `usercmd_t`.
    case userCommand = 211

    /// The kinds of the call's argument words in order, as `SV_GameSystemCalls` (`sv_game.c`) reads them: `i` for
    /// `args[n]`, `f` for `VMF(n)` and `a` for `VMA(n)`.
    var signature: String {
        switch self {
        case .setUp, .shutDown: ""
        case .loadMap: "a"
        case .setVariable: "aa"
        case .variable: "aai"
        case .startFrame: "f"
        case .updateEntity, .userCommand: "ia"
        case .test: "iaaa"
        case .consoleMessage: "iai"
        case .snapshotEntity: "ii"
        }
    }
}
