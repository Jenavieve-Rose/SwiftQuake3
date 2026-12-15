// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The console that commands run in: its buffer, commands and variables, and what they need from outside.
///
/// The engine's host conforms to this, and so do tests. A conforming type holds the state and says how to
/// print, read a script and forward a line. The protocol's extensions give it id's command execution
/// (`cmd.c`) and the built-in commands, which ``registerVariableCommands()`` and ``registerCommands()`` add.
///
/// ```swift
/// host.registerVariableCommands()
/// host.registerCommands()
/// host.addCommandText("exec autoexec.cfg\n")
/// try host.executeCommandBuffer()
/// ```
public protocol CommandContext: SendableMetatype {
    /// The text waiting to run.
    var commandBuffer: CommandBuffer { get set }

    /// The commands that can run.
    var commands: CommandRegistry<Self> { get set }

    /// The console's variables.
    var variables: ConsoleVariables { get set }

    /// Prints text on the console (`Com_Printf`).
    ///
    /// - Parameter text: The text, with its line breaks.
    mutating func print(_ text: String)

    /// Prints text that only shows when `developer` is set (`Com_DPrintf`).
    ///
    /// - Parameter text: The text, with its line breaks.
    mutating func printDeveloper(_ text: String)

    /// Returns a script's text (`FS_ReadFile`).
    ///
    /// - Parameter path: The script's path in the game's folders, such as `autoexec.cfg`.
    /// - Returns: The text, or `nil` when there is no such file.
    mutating func readScript(at path: String) -> String?

    /// Offers a line that is neither a command nor a variable to the game modules and the server.
    ///
    /// - Parameter arguments: The line. ``CommandArguments/original`` has its quotes.
    /// - Throws: `EngineError` when a module that takes the line fails.
    mutating func forward(_ arguments: CommandArguments) throws(EngineError)
}

extension CommandContext {
    /// Adds a command, and says so on the console when its name is taken (`Cmd_AddCommand`, `cmd.c`).
    ///
    /// ```swift
    /// host.addCommand("quit") { _, host in host.isQuitting = true }
    /// ```
    ///
    /// - Parameters:
    ///   - name: The command's name.
    ///   - handler: The closure that carries it out.
    public mutating func addCommand(_ name: String, handler: @escaping CommandRegistry<Self>.Handler) {
        if !commands.add(name, handler: handler) { print("Cmd_AddCommand: \(name) already defined\n") }
    }

    /// Adds text after the commands waiting to run (`Cbuf_AddText`).
    ///
    /// ```swift
    /// host.addCommandText("map q3dm1\n")
    /// ```
    ///
    /// - Parameter text: The text, with a line break if it is whole. Text that doesn't fit is reported on the
    ///   console and dropped.
    public mutating func addCommandText(_ text: String) {
        do { try commandBuffer.append(text) } catch { print(error.message) }
    }

    /// Adds a line before the commands waiting to run (`Cbuf_InsertText`).
    ///
    /// ```swift
    /// host.insertCommandText("exec q3config.cfg")
    /// ```
    ///
    /// - Parameter text: The text, which gets a line break. Text that doesn't fit is reported on the console
    ///   and dropped.
    public mutating func insertCommandText(_ text: String) {
        do { try commandBuffer.insert(text) } catch { print(error.message) }
    }

    /// Runs one line without the buffer, or the whole buffer when the line is empty (`EXEC_NOW`, `cmd.c`).
    ///
    /// ```swift
    /// try host.executeNow("vid_restart")
    /// ```
    ///
    /// - Parameter line: The line, in which a semicolon separates nothing.
    /// - Throws: ``EngineError`` from a command.
    public mutating func executeNow(_ line: String) throws(EngineError) {
        if line.isEmpty { try executeCommandBuffer() } else { try execute(line) }
    }

    /// Runs the waiting commands until the buffer is empty or a `wait` is reached (`Cbuf_Execute`).
    ///
    /// The host calls this once a frame and after it adds startup scripts.
    ///
    /// ```swift
    /// try host.executeCommandBuffer()
    /// ```
    ///
    /// - Throws: ``EngineError`` from a command. The lines after it stay for the next call.
    public mutating func executeCommandBuffer() throws(EngineError) {
        while let line = commandBuffer.nextLine() { try execute(line) }
    }

    /// Prints what the variables had to say since the last call.
    ///
    /// Running a line does this by itself. Call it after changing variables from code.
    ///
    /// ```swift
    /// try host.variables.set("sv_hostname", to: "noname")
    /// host.printVariableNotices()
    /// ```
    public mutating func printVariableNotices() {
        for notice in variables.takeNotices() {
            if notice.isForDevelopers { printDeveloper(notice.text) } else { print(notice.text) }
        }
    }

    /// Runs one line: a command, else a variable, else whatever the game makes of it (`Cmd_ExecuteString`).
    ///
    /// - Parameter line: The line.
    /// - Throws: ``EngineError`` from the command.
    private mutating func execute(_ line: String) throws(EngineError) {
        let arguments = CommandArguments(tokenizing: line)
        guard arguments.count > 0 else { return }
        defer { printVariableNotices() }
        if case .handler(let handler) = commands.command(named: arguments[0]) {
            try handler(arguments, &self)
        } else if try !runVariable(arguments) {
            try forward(arguments)
        }
    }
}
