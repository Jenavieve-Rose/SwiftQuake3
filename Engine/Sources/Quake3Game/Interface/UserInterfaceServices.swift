// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation

/// A type that answers the native `q3_ui` module's calls to the client: the `trap_*` functions of
/// `ui_syscalls.c` that baseq3's menus use.
///
/// Each method does what the client does for the matching `UserInterfaceImport` call of the bytecode, with
/// Swift values in place of the module's memory, so both modules see the same answers (design doc D-5). Where
/// the bytecode passes a buffer and its size, the method returns the whole text and the module cuts it as its
/// buffer would. The rankings' calls (`trap_CL_UI_Rank*`) are not here: those menus are not in `ui.qvm`.
///
/// The renderer's and the sound system's calls are in ``UserInterfaceSceneServices``; the keys, the connection
/// and the server lists in ``UserInterfaceStateServices``. This protocol refines both.
///
/// ```swift
/// let variable = try services.registerVariable(named: "ui_ffa_fraglimit", defaultValue: "20", flags: .archive)
/// try services.executeText("d1\n", timing: .append)
/// ```
public protocol UserInterfaceServices: UserInterfaceSceneServices, UserInterfaceStateServices {
    // MARK: Console

    /// Prints text on the console (`trap_Print`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String)

    /// Returns the milliseconds since the program started (`trap_Milliseconds`).
    ///
    /// - Returns: The time in milliseconds.
    func milliseconds() -> Int32

    /// Registers a console variable and returns the module's copy of it (`trap_Cvar_Register`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: The value it takes when it has none yet.
    ///   - flags: Its flags, joined with any it has.
    /// - Returns: The copy, up to date.
    /// - Throws: `EngineError` when the name or value is not allowed.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable

    /// Brings the module's copy of a console variable up to date (`trap_Cvar_Update`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop(_:)` when the handle is not a variable or the value is too long.
    func update(_ variable: inout GameVariable) throws(EngineError)

    /// Sets a console variable (`trap_Cvar_Set`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the name or value is not allowed.
    func setVariable(_ name: String, to value: String) throws(EngineError)

    /// Sets a console variable to a number, written as `Cvar_SetValue` writes it (`trap_Cvar_SetValue`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The number.
    /// - Throws: `EngineError` when the name is not allowed.
    func setVariableValue(_ name: String, to value: Float) throws(EngineError)

    /// Returns a console variable's value as a number, 0 when there is none (`trap_Cvar_VariableValue`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableValue(_ name: String) -> Float

    /// Returns a console variable's value, or the empty string (`trap_Cvar_VariableStringBuffer`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value, whole; the caller cuts it to its buffer's size.
    func variableText(_ name: String) -> String

    /// Puts a console variable back to its default value (`trap_Cvar_Reset`).
    ///
    /// - Parameter name: The variable's name.
    func resetVariable(_ name: String)

    /// Creates a console variable if there is none (`trap_Cvar_Create`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its default value.
    ///   - flags: Its flags.
    /// - Throws: `EngineError` when the name or value is not allowed.
    func createVariable(_ name: String, value: String, flags: ConsoleVariableFlags) throws(EngineError)

    /// The number of words of the command being run, its name included (`trap_Argc`).
    var argumentCount: Int { get }

    /// Returns a word of the command being run, or the empty string past the last (`trap_Argv`).
    ///
    /// - Parameter index: The word's number; 0 is the command's name.
    /// - Returns: The word, whole; the caller cuts it to its buffer's size.
    func argument(_ index: Int) -> String

    /// Runs or queues console text (`trap_Cmd_ExecuteText`).
    ///
    /// - Parameters:
    ///   - text: The commands, each ended by a new line or semicolon.
    ///   - timing: When they run.
    /// - Throws: `EngineError` when text run at once fails.
    func executeText(_ text: String, timing: ConsoleTiming) throws(EngineError)

    /// Draws the screen now, calling `module` back for the menus' part (`trap_UpdateScreen`).
    ///
    /// - Parameter module: The module that is running, which is out of the client's property while it runs.
    /// - Throws: `EngineError` when drawing fails.
    func updateScreen<Module: UserInterfaceModule & ~Copyable>(in module: inout Module) throws(EngineError)

    /// Returns the bytes left for the module, a constant on this engine (`trap_MemoryRemaining`).
    ///
    /// - Returns: The number of bytes.
    func memoryRemaining() -> Int32

    // MARK: Files

    /// Opens a file (`trap_FS_FOpenFile`).
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - mode: What to open it for.
    /// - Returns: The handle and the size in bytes, or `nil` when the file can't be opened.
    /// - Throws: `EngineError` when no handle is free or the file is damaged.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)?

    /// Reads bytes from a file (`trap_FS_Read`).
    ///
    /// - Parameters:
    ///   - count: The most bytes to read.
    ///   - handle: The file.
    /// - Returns: The bytes read.
    /// - Throws: `EngineError` when the handle is bad or the file is damaged.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8]

    /// Writes bytes to a file (`trap_FS_Write`).
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - handle: The file.
    /// - Throws: `EngineError` when the handle is bad.
    func writeFile(_ bytes: [UInt8], to handle: GameFileHandle) throws(EngineError)

    /// Closes a file (`trap_FS_FCloseFile`).
    ///
    /// - Parameter handle: The file.
    func closeFile(_ handle: GameFileHandle)

    /// Lists a folder's files, or the mods for `$modlist` (`trap_FS_GetFileList`).
    ///
    /// For the mods each entry is two names: the folder, then its description, as the bytecode's buffer holds
    /// them one after the other.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - fileExtension: The extension, with its dot, or empty for every file.
    ///   - capacity: The size of the module's buffer, in bytes; names that would not fit are left out.
    /// - Returns: The names that fit, in the order the buffer holds them.
    func listFiles(in folder: String, extension fileExtension: String, capacity: Int) -> [String]
}
