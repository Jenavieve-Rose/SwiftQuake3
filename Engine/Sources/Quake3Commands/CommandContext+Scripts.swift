// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The built-in commands that run scripts and list commands (`cmd.c`).
extension CommandContext {
    /// Adds `cmdlist`, `exec`, `vstr`, `echo` and `wait` (`Cmd_Init`).
    ///
    /// ```swift
    /// host.registerCommands()
    /// ```
    public mutating func registerCommands() {
        addCommand("cmdlist") { arguments, console in console.listCommands(arguments) }
        addCommand("exec") { arguments, console in console.runScript(arguments) }
        addCommand("vstr") { arguments, console in console.runVariableText(arguments) }
        addCommand("echo") { arguments, console in
            console.print(arguments.tokens.dropFirst().map { $0 + " " }.joined() + "\n")
        }
        addCommand("wait") { arguments, console in
            console.commandBuffer.waitFrames = arguments.count == 2 ? arguments[1].integerPrefix : 1
        }
    }

    /// Prints the names of the commands, or of those a pattern matches (`Cmd_List_f`).
    ///
    /// - Parameter arguments: The line, with an optional pattern.
    private mutating func listCommands(_ arguments: CommandArguments) {
        let pattern = WildcardPattern(arguments[1])
        let names = commands.names.filter { arguments.count < 2 || pattern.matches($0) }
        print(names.map { $0 + "\n" }.joined() + "\(names.count) commands\n")
    }

    /// Puts a script's text before the waiting commands (`Cmd_Exec_f`).
    ///
    /// - Parameter arguments: The line, with the script's path. `.cfg` is added when it has no extension.
    private mutating func runScript(_ arguments: CommandArguments) {
        guard arguments.count == 2 else {
            print("exec <filename> : execute a script file\n")
            return
        }
        let limit = GamePath.maximumLength - 1
        let name = String(gameBytes: arguments[1].gameBytes.prefix(limit))
        let path = GamePath.adding(defaultExtension: ".cfg", to: name)
        guard let text = readScript(at: String(gameBytes: path.gameBytes.prefix(limit))) else {
            print("couldn't exec \(arguments[1])\n")
            return
        }
        print("execing \(arguments[1])\n")
        insertCommandText(text)
    }

    /// Puts a variable's value before the waiting commands (`Cmd_Vstr_f`).
    ///
    /// - Parameter arguments: The line, with the variable's name.
    private mutating func runVariableText(_ arguments: CommandArguments) {
        guard arguments.count == 2 else {
            print("vstr <variablename> : execute a variable command\n")
            return
        }
        insertCommandText(variables.string(arguments[1]) + "\n")
    }
}
