// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The client's answers to the native user interface: the same work as the bytecode's system calls
/// (``UserInterfaceBridge``), with Swift values in place of the module's memory.
///
/// The native module holds this object for its lifetime, and the client owns the module, so the reference back to
/// the client is `unowned`. Each answer does what the matching `case` of the bytecode's handler does, so a menu
/// session gives the same render and sound calls and console text whichever module runs (test T13.8).
///
/// ```swift
/// userInterface = .native(NativeUserInterface(services: NativeUserInterfaceServices(client: self)))
/// ```
final class NativeUserInterfaceServices: UserInterfaceServices {
    /// The client that answers.
    unowned let client: GameClient

    /// Creates the answers of a client.
    ///
    /// - Parameter client: The client, which owns the module that holds this object.
    init(client: GameClient) { self.client = client }

    // MARK: Console

    /// Prints text on the console (`trap_Print`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String) { client.print(text) }

    /// Returns the engine's clock in milliseconds (`trap_Milliseconds`).
    ///
    /// - Returns: The time.
    func milliseconds() -> Int32 { client.environment.milliseconds() }

    /// Registers a console variable and returns the module's copy of it (`trap_Cvar_Register`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: Its value when the user has set none.
    ///   - flags: Its flags.
    /// - Returns: The copy, up to date.
    /// - Throws: `EngineError` when the variable can't be made or its value is too long.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable {
        let handle = try client.variables.register(name, defaultValue: defaultValue, flags: flags)
        client.shell.printVariableNotices()
        var copy = GameVariable(handle: handle.rawValue)
        try update(&copy)
        return copy
    }

    /// Brings the module's copy of a variable up to date, when it changed since (`trap_Cvar_Update`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop(_:)` when the handle is out of range or the value is too long for the copy.
    func update(_ variable: inout GameVariable) throws(EngineError) {
        let variables = client.variables
        guard variable.handle >= 0, variable.handle < variables.slotCount else {
            throw .drop("Cvar_Update: handle out of range")
        }
        guard let current = variables[ConsoleVariableHandle(rawValue: variable.handle)],
            Int32(truncatingIfNeeded: current.modificationCount) != variable.modificationCount
        else { return }
        let length = current.value.gameBytes.count
        guard length + 1 <= GameClient.variableValueCapacity else {
            throw .drop("Cvar_Update: src \(current.value) length \(length) exceeds MAX_CVAR_VALUE_STRING")
        }
        variable.modificationCount = Int32(truncatingIfNeeded: current.modificationCount)
        variable.value = current.number
        variable.integer = current.integer
        variable.text = current.value
    }

    /// Sets a console variable (`trap_Cvar_Set`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariable(_ name: String, to value: String) throws(EngineError) { try client.setVariable(name, to: value) }

    /// Sets a console variable to a number (`trap_Cvar_SetValue`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariableValue(_ name: String, to value: Float) throws(EngineError) {
        _ = try client.variables.set(name, to: value)
        client.shell.printVariableNotices()
    }

    /// Returns a console variable's value as a number, 0 when there is none (`trap_Cvar_VariableValue`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableValue(_ name: String) -> Float { client.variables.number(name) }

    /// Returns a console variable's value, empty when there is none (`trap_Cvar_VariableStringBuffer`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableText(_ name: String) -> String { client.variables.string(name) }

    /// Sets a console variable back to its default (`trap_Cvar_Reset`).
    ///
    /// - Parameter name: The variable's name.
    func resetVariable(_ name: String) {
        client.variables.reset(name)
        client.shell.printVariableNotices()
    }

    /// Makes a console variable without keeping a copy (`trap_Cvar_Create`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its default value.
    ///   - flags: Its flags.
    /// - Throws: `EngineError` when the variable can't be made.
    func createVariable(_ name: String, value: String, flags: ConsoleVariableFlags) throws(EngineError) {
        try client.variables.register(name, defaultValue: value, flags: flags)
        client.shell.printVariableNotices()
    }

    /// The number of words of the command being run (`trap_Argc`).
    var argumentCount: Int { client.arguments.count }

    /// Returns a word of the command being run, or the empty string past the last (`trap_Argv`).
    ///
    /// - Parameter index: The word's number; 0 is the command's name.
    /// - Returns: The word.
    func argument(_ index: Int) -> String { client.argument(Int32(clamping: index)) }

    /// Runs or queues console text (`trap_Cmd_ExecuteText`).
    ///
    /// - Parameters:
    ///   - text: The commands.
    ///   - timing: When they run.
    /// - Throws: `EngineError` when a command run now fails.
    func executeText(_ text: String, timing: ConsoleTiming) throws(EngineError) {
        try client.executeText(text, timing: timing.rawValue)
    }

    /// Draws the screen now, calling `module` back for the user interface's part (`trap_UpdateScreen`).
    ///
    /// - Parameter module: The module that is running, which is out of the client's property while it runs.
    /// - Throws: `EngineError` when drawing fails.
    func updateScreen<Module: UserInterfaceModule & ~Copyable>(in module: inout Module) throws(EngineError) {
        let client = client
        try client.updateScreen { kind, command, values throws(EngineError) in
            guard kind == .userInterface else { return try client.callModule(kind, command, values) }
            return try LoadedUserInterface.callNative(&module, command, values).get()
        }
    }

    /// Returns the bytes left for the module, a constant on this engine (`trap_MemoryRemaining`).
    ///
    /// - Returns: The number of bytes.
    func memoryRemaining() -> Int32 { GameClient.memoryRemaining }

    // MARK: Files

    /// Opens a file (`trap_FS_FOpenFile`).
    ///
    /// The length is the file's size when it is opened for reading and 0 otherwise, as the bytecode's call
    /// answers.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - mode: What to open it for.
    /// - Returns: The handle and the length, or `nil` when there is no such file.
    /// - Throws: `EngineError` when no handle is free or the file is damaged.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)? {
        guard let opened = try client.files.open(path, for: mode) else { return nil }
        return (opened.handle, mode == .reading ? Int(Int32(truncatingIfNeeded: opened.length)) : 0)
    }

    /// Reads bytes from an open file (`trap_FS_Read`).
    ///
    /// - Parameters:
    ///   - count: The most bytes to read.
    ///   - handle: The file.
    /// - Returns: The bytes read.
    /// - Throws: `EngineError` for a bad handle.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8] {
        try client.files.read(upTo: count, from: handle)
    }

    /// Writes bytes to an open file (`trap_FS_Write`).
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - handle: The file.
    /// - Throws: `EngineError` for a bad handle.
    func writeFile(_ bytes: [UInt8], to handle: GameFileHandle) throws(EngineError) {
        try client.files.write(bytes, to: handle)
    }

    /// Closes an open file (`trap_FS_FCloseFile`).
    ///
    /// - Parameter handle: The file.
    func closeFile(_ handle: GameFileHandle) { client.files.close(handle) }

    /// Returns the names of a folder's files that fit a buffer of `capacity` bytes (`trap_FS_GetFileList`).
    ///
    /// The folder `$modlist` lists the mods instead, each as its folder then its description. A name takes its
    /// bytes and a zero byte, and the list stops before the first entry that would not leave room for the end,
    /// as ``GameClient/listFiles(in:extension:into:size:in:)`` writes it for the bytecode.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - fileExtension: The extension, or an empty text for every file.
    ///   - capacity: The bytecode's buffer size.
    /// - Returns: The names.
    func listFiles(in folder: String, extension fileExtension: String, capacity: Int) -> [String] {
        let entries: [[String]] =
            folder.matchesIgnoringCase("$modlist")
            ? client.files.mods().map { [$0.folder, $0.title] }
            : client.files.listFiles(in: folder, extension: fileExtension).map { [$0] }
        var used = 0
        var names: [String] = []
        for entry in entries {
            let length = entry.reduce(0) { $0 + $1.gameBytes.count + 1 }
            guard used + length + entry.count < capacity else { break }
            used += length
            names += entry
        }
        return names
    }
}
