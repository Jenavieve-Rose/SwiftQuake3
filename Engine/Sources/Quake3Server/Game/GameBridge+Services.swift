// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking

/// The bridge does for the native game module what its system calls do for the bytecode one (design doc D-5).
///
/// Each service is the work its system call does once the arguments are read from the module's memory; the system
/// calls in ``GameBridge/performConsoleCall(_:_:in:)`` and the others call the same functions.
extension GameBridge: GameServices {
    /// Returns the milliseconds since the engine started (`Sys_Milliseconds`).
    ///
    /// - Returns: The time.
    func milliseconds() -> Int32 { environment.milliseconds() }

    /// Creates a console variable, or finds the one that exists, and returns the module's copy of it
    /// (`Cvar_Register`, `cvar.c`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: Its value when nothing set it.
    ///   - flags: How the engine treats it.
    /// - Returns: The copy.
    /// - Throws: `EngineError` when there is no room for the variable or its value is too long for the copy.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable {
        let handle = try variables.register(name, defaultValue: defaultValue, flags: flags)
        printNotices()
        var copy = GameVariable(handle: handle.rawValue)
        try update(&copy)
        return copy
    }

    /// Brings the module's copy of a variable up to date, when it changed since (`Cvar_Update`, `cvar.c`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop` when the handle is out of range or the value is too long for the copy.
    func update(_ variable: inout GameVariable) throws(EngineError) {
        guard variable.handle >= 0, variable.handle < variables.slotCount else {
            throw .drop("Cvar_Update: handle out of range")
        }
        guard let current = variables[ConsoleVariableHandle(rawValue: variable.handle)],
            Int32(truncatingIfNeeded: current.modificationCount) != variable.modificationCount
        else { return }
        let length = current.value.gameBytes.count
        guard length + 1 <= Self.variableValueCapacity else {
            throw .drop("Cvar_Update: src \(current.value) length \(length) exceeds MAX_CVAR_VALUE_STRING")
        }
        variable.modificationCount = Int32(truncatingIfNeeded: current.modificationCount)
        variable.value = current.number
        variable.integer = current.integer
        variable.text = current.value
    }

    /// Sets a console variable (`Cvar_Set`, `cvar.c`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariable(_ name: String, to value: String) throws(EngineError) {
        try variables.set(name, to: value)
        printNotices()
    }

    /// Returns a console variable's value as a whole number, or 0 when there is none
    /// (`Cvar_VariableIntegerValue`, `cvar.c`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The number.
    func variableInteger(_ name: String) -> Int32 { variables.integer(name) }

    /// Returns a console variable's value, or nothing when there is none (`Cvar_VariableStringBuffer`, `cvar.c`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableText(_ name: String) -> String { variables.string(name) }

    /// The number of words in the command being run (`Cmd_Argc`, `cmd.c`).
    var argumentCount: Int { arguments.count }

    /// Returns a word of the command being run, or nothing past the last (`Cmd_ArgvBuffer`, `cmd.c`).
    ///
    /// - Parameter index: The word's index; 0 is the command.
    /// - Returns: The word.
    func argument(_ index: Int) -> String {
        arguments.tokens.indices.contains(index) ? arguments.tokens[index] : ""
    }

    /// Gives the console text to run (`Cbuf_ExecuteText`, `cmd.c`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - timing: When it runs.
    func executeConsoleText(_ text: String, timing: ConsoleTiming) {
        add(ConsoleCommand(timing: timing, text: text))
    }

    /// Opens a file (`FS_FOpenFileByMode`, `files.c`).
    ///
    /// - Parameters:
    ///   - path: The file's path in the game's folders.
    ///   - mode: Whether to read, write or append.
    /// - Returns: The file's handle and length, or `nil` when it can't be opened.
    /// - Throws: `EngineError` when the engine stops on the path.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)? {
        try files.open(path, for: mode).map { ($0.handle, $0.length) }
    }

    /// Reads the next bytes of a file (`FS_Read2`, `files.c`).
    ///
    /// - Parameters:
    ///   - count: How many bytes to read.
    ///   - handle: The file's handle.
    /// - Returns: The bytes, fewer at the end of the file.
    /// - Throws: `EngineError` when the handle names no open file.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8] {
        try files.read(upTo: count, from: handle)
    }

    /// Writes bytes to a file (`FS_Write`, `files.c`).
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - handle: The file's handle.
    /// - Throws: `EngineError` when the handle names no open file.
    func writeFile(_ bytes: [UInt8], to handle: GameFileHandle) throws(EngineError) {
        try files.write(bytes, to: handle)
    }

    /// Closes a file (`FS_FCloseFile`, `files.c`).
    ///
    /// - Parameter handle: The file's handle.
    func closeFile(_ handle: GameFileHandle) { files.close(handle) }

    /// Lists a folder's files, or the mods for `$modlist`, as many as the module's buffer holds
    /// (`FS_GetFileList`, `files.c`).
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - fileExtension: The extension, with its dot, or empty for every file.
    ///   - capacity: The size of the module's buffer, in bytes.
    /// - Returns: The names that fit, in the order the buffer holds them.
    func listFiles(in folder: String, extension fileExtension: String, capacity: Int) -> [String] {
        let entries: [[String]] =
            folder.matchesIgnoringCase("$modlist")
            ? files.mods().map { [$0.folder, $0.title] }
            : files.listFiles(in: folder, extension: fileExtension).map { [$0] }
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

    /// Sends a reliable command to one client or to all (`SV_GameSendServerCommand`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - text: The command.
    ///   - client: The client's number, or `nil` for every client; a number that names no slot does nothing.
    ///   - game: The module.
    /// - Throws: `EngineError` when the module fails.
    func sendServerCommand<Game: GameModule & ~Copyable>(
        _ text: String, to client: Int?, in game: inout Game
    ) throws(EngineError) {
        guard let client else { return try sendServerCommand(text, in: &game) }
        if isClient(client) { try sendServerCommand(text, to: client, in: &game) }
    }

    /// Returns a configstring (`SV_GetConfigstring`, `sv_init.c`).
    ///
    /// - Parameter index: The configstring's index.
    /// - Returns: The text.
    /// - Throws: `EngineError.drop` when the index is out of range.
    func configurationString(at index: Int) throws(EngineError) -> String {
        guard 0..<ConfigurationStrings.count ~= index else {
            throw .drop("SV_GetConfigstring: bad index \(index)\n")
        }
        return configurationStrings[index]
    }

    /// Returns a client's settings (`SV_GetUserinfo`, `sv_init.c`).
    ///
    /// - Parameter client: The client's number.
    /// - Returns: The info string.
    /// - Throws: `EngineError.drop` when the number names no slot.
    func userInfo(of client: Int) throws(EngineError) -> String {
        guard isClient(client) else { throw .drop("SV_GetUserinfo: bad index \(client)\n") }
        return clients[client].userInfo
    }

    /// Returns the server's information, the variables marked for it (`Cvar_InfoString`, `cvar.c`).
    ///
    /// - Returns: The info string.
    func serverInformation() -> String {
        let text = variables.infoString(of: .serverInfo, size: .standard).text
        printNotices()
        return text
    }

    /// Returns a client's last command (`SV_GetUsercmd`, `sv_game.c`).
    ///
    /// - Parameter client: The client's number.
    /// - Returns: The command.
    /// - Throws: `EngineError.drop` when the number names no slot.
    func userCommand(of client: Int) throws(EngineError) -> UserCommand {
        guard isClient(client) else { throw .drop("SV_GetUsercmd: bad clientNum:\(client)") }
        return clients[client].lastCommand
    }

    /// Returns the next word of the level's entity text, or `nil` at its end (`SV_GetEntityToken`, `sv_game.c`).
    ///
    /// - Returns: The word.
    func entityToken() -> String? {
        let word = entityText.next() ?? ""
        return entityText.isAtEnd && word.isEmpty ? nil : word
    }

    /// Returns the local date and time (`Com_RealTime`, `common.c`).
    ///
    /// - Returns: The seconds since the start of 1970, cut to 32 bits, and the date's parts.
    func realTime() -> (seconds: Int32, date: GameDate) {
        let date = environment.now()
        let seconds = Int32(truncatingIfNeeded: Int64(date.timeIntervalSince1970.rounded(.down)))
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.second, .minute, .hour, .day, .month, .year, .weekday], from: date)
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let isSummerTime = calendar.timeZone.isDaylightSavingTime(for: date)
        let fields = [
            parts.second ?? 0, parts.minute ?? 0, parts.hour ?? 0, parts.day ?? 1, (parts.month ?? 1) - 1,
            (parts.year ?? 1900) - 1900, (parts.weekday ?? 1) - 1, dayOfYear - 1, isSummerTime ? 1 : 0,
        ]
        return (seconds, GameDate(fields: fields.map { Int32(truncatingIfNeeded: $0) }))
    }
}
