// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation
public import Quake3Networking

/// A type that does for the native game module what the engine does for the bytecode one: the module's imports
/// (`gameImport_t`, `g_public.h`), as typed calls; the bot library's calls are ``GameBotServices``.
///
/// The server's bridge conforms, and its bytecode system calls come to the same work, so both modules get the same
/// answers (design doc D-5). A call about entities gets the module itself, through which the server reads and
/// writes what they share, and names an entity by its handle in the module (``GameState/entity(_:in:)``).
///
/// ```swift
/// try services.link(game.entity(3, in: layout), in: &game)
/// let hit = try services.trace(query, passing: 3, in: &game)
/// ```
public protocol GameServices: GameWorldServices, GameBotServices {
    /// Prints text on the server's console (`trap_Printf`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String)

    /// Returns the milliseconds since the engine started (`trap_Milliseconds`).
    ///
    /// - Returns: The time.
    func milliseconds() -> Int32

    /// Creates a console variable, or finds the one that exists, and returns the module's copy of it
    /// (`trap_Cvar_Register`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: Its value when nothing set it.
    ///   - flags: How the engine treats it.
    /// - Returns: The copy, filled as ``update(_:)`` fills it.
    /// - Throws: `EngineError` when there is no room for the variable or its value is too long for the copy.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable

    /// Brings the module's copy of a variable up to date, when it changed since (`trap_Cvar_Update`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop` when the handle is out of range or the value is too long for the copy.
    func update(_ variable: inout GameVariable) throws(EngineError)

    /// Sets a console variable (`trap_Cvar_Set`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariable(_ name: String, to value: String) throws(EngineError)

    /// Returns a console variable's value as a whole number, or 0 when there is none
    /// (`trap_Cvar_VariableIntegerValue`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The number.
    func variableInteger(_ name: String) -> Int32

    /// Returns a console variable's value, or nothing when there is none (`trap_Cvar_VariableStringBuffer`).
    ///
    /// The module cuts it to its buffer, as `Q_strncpyz` does.
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableText(_ name: String) -> String

    /// The number of words in the command being run (`trap_Argc`).
    var argumentCount: Int { get }

    /// Returns a word of the command being run, or nothing past the last (`trap_Argv`).
    ///
    /// - Parameter index: The word's index; 0 is the command.
    /// - Returns: The word.
    func argument(_ index: Int) -> String

    /// Runs console text now or puts it in the console's buffer (`trap_SendConsoleCommand`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - timing: When it runs.
    func executeConsoleText(_ text: String, timing: ConsoleTiming)

    /// Opens a file (`trap_FS_FOpenFile`).
    ///
    /// - Parameters:
    ///   - path: The file's path in the game's folders.
    ///   - mode: Whether to read, write or append.
    /// - Returns: The file's handle and, when reading, its length; `nil` when it can't be opened.
    /// - Throws: `EngineError` when the engine stops on the path.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)?

    /// Reads the next bytes of a file (`trap_FS_Read`).
    ///
    /// - Parameters:
    ///   - count: How many bytes to read.
    ///   - handle: The file's handle.
    /// - Returns: The bytes, fewer at the end of the file.
    /// - Throws: `EngineError` when the handle names no open file.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8]

    /// Writes bytes to a file (`trap_FS_Write`).
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - handle: The file's handle.
    /// - Throws: `EngineError` when the handle names no open file.
    func writeFile(_ bytes: [UInt8], to handle: GameFileHandle) throws(EngineError)

    /// Closes a file (`trap_FS_FCloseFile`).
    ///
    /// - Parameter handle: The file's handle.
    func closeFile(_ handle: GameFileHandle)

    /// Lists a folder's files, or the mods for `$modlist` (`trap_FS_GetFileList`).
    ///
    /// For the mods each entry is two names: the folder, then its description, as the bytecode's buffer holds
    /// them one after the other.
    ///
    /// ```swift
    /// let names = services.listFiles(in: "scripts", extension: ".bot", capacity: 1024)
    /// ```
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - fileExtension: The extension, with its dot, or empty for every file.
    ///   - capacity: The size of the module's buffer, in bytes; names that would not fit are left out.
    /// - Returns: The names that fit, in the order the buffer holds them.
    func listFiles(in folder: String, extension fileExtension: String, capacity: Int) -> [String]

    /// Disconnects a client, which the game hears of through ``GameModule/disconnect(client:)``
    /// (`trap_DropClient`).
    ///
    /// A number that names no client slot does nothing.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - reason: What the client and the others are told.
    ///   - game: The module.
    /// - Throws: `EngineError` when the module stops.
    func dropClient<Game: GameModule & ~Copyable>(
        _ client: Int, reason: String, in game: inout Game
    ) throws(EngineError)

    /// Sends a reliable command to one client or to all (`trap_SendServerCommand`).
    ///
    /// A number that names no client slot does nothing. A client whose commands overflow is dropped, which the game
    /// hears of at once.
    ///
    /// - Parameters:
    ///   - text: The command.
    ///   - client: The client's number, or `nil` for every client.
    ///   - game: The module.
    /// - Throws: `EngineError` when the module stops.
    func sendServerCommand<Game: GameModule & ~Copyable>(
        _ text: String, to client: Int?, in game: inout Game
    ) throws(EngineError)

    /// Changes a configstring, and tells the clients (`trap_SetConfigstring`).
    ///
    /// A client whose commands overflow is dropped, which the game hears of at once.
    ///
    /// - Parameters:
    ///   - text: The new text.
    ///   - index: The configstring's index.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the index is out of range, and `EngineError` when the module stops.
    func setConfigurationString<Game: GameModule & ~Copyable>(
        _ text: String, at index: Int, in game: inout Game
    ) throws(EngineError)

    /// Returns a configstring (`trap_GetConfigstring`).
    ///
    /// - Parameter index: The configstring's index.
    /// - Returns: The text.
    /// - Throws: `EngineError.drop` when the index is out of range.
    func configurationString(at index: Int) throws(EngineError) -> String

    /// Returns a client's user information (`trap_GetUserinfo`).
    ///
    /// - Parameter client: The client's number.
    /// - Returns: The info string.
    /// - Throws: `EngineError.drop` when the number names no client slot.
    func userInfo(of client: Int) throws(EngineError) -> String

    /// Changes a client's user information (`trap_SetUserinfo`).
    ///
    /// - Parameters:
    ///   - text: The info string.
    ///   - client: The client's number.
    /// - Throws: `EngineError.drop` when the number names no client slot or the text is too long.
    func setUserInfo(_ text: String, of client: Int) throws(EngineError)

    /// Returns the server's information, the variables marked for it (`trap_GetServerinfo`).
    ///
    /// - Returns: The info string.
    func serverInformation() -> String

    /// Returns a client's last command (`trap_GetUsercmd`).
    ///
    /// - Parameter client: The client's number.
    /// - Returns: The command.
    /// - Throws: `EngineError.drop` when the number names no client slot.
    func userCommand(of client: Int) throws(EngineError) -> UserCommand

    /// Returns the next word of the level's entity text, or `nil` at its end (`trap_GetEntityToken`).
    ///
    /// - Returns: The word.
    func entityToken() -> String?

    /// Returns the local date and time (`trap_RealTime`).
    ///
    /// - Returns: The seconds since the start of 1970, cut to 32 bits, and the date's parts.
    func realTime() -> (seconds: Int32, date: GameDate)

    /// Gives a bot the first free client slot (`trap_BotAllocateClient`).
    ///
    /// - Parameter game: The module, whose entity for the slot gets its number.
    /// - Returns: The slot's number, or `nil` when every slot is in use.
    func allocateBotClient<Game: GameState & ~Copyable>(in game: inout Game) -> Int?

    /// Gives a bot's slot back (`trap_BotFreeClient`).
    ///
    /// - Parameters:
    ///   - client: The slot's number.
    ///   - game: The module, whose entity for the slot loses its bot flag.
    /// - Throws: `EngineError.drop` when the number names no client slot.
    func freeBotClient<Game: GameState & ~Copyable>(_ client: Int, in game: inout Game) throws(EngineError)
}
