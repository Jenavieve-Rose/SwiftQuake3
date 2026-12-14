// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The built-in commands that show and change variables (`cvar.c`).
extension CommandContext {
    /// Adds `toggle`, `set` and its variants, `reset`, `cvarlist` and `cvar_restart` (`Cvar_Init`).
    ///
    /// ```swift
    /// host.registerVariableCommands()
    /// ```
    public mutating func registerVariableCommands() {
        addCommand("toggle") { arguments, console throws(EngineError) in try console.toggle(arguments) }
        addCommand("set") { arguments, console throws(EngineError) in try console.set(arguments) }
        addFlaggingSet("sets", .serverInfo)
        addFlaggingSet("setu", .userInfo)
        addFlaggingSet("seta", .archive)
        addCommand("reset") { arguments, console in
            guard arguments.count == 2 else { return console.print("usage: reset <variable>\n") }
            console.variables.reset(arguments[1], by: .player)
        }
        addCommand("cvarlist") { arguments, console in console.listVariables(arguments) }
        addCommand("cvar_restart") { _, console in console.variables.restart() }
    }

    /// Shows or sets the variable that a line starts with (`Cvar_Command`).
    ///
    /// - Parameter arguments: The line. Without a second word it only shows the variable.
    /// - Returns: `true` if there is such a variable; otherwise, `false`.
    /// - Throws: ``EngineError`` when there are too many variables, which setting one that exists never causes.
    mutating func runVariable(_ arguments: CommandArguments) throws(EngineError) -> Bool {
        guard let variable = variables[arguments[0]] else { return false }
        if arguments.count > 1 {
            try variables.set(variable.name, to: arguments[1], by: .player)
            return true
        }
        print("\"\(variable.name)\" is:\"\(variable.value)^7\" default:\"\(variable.resetValue)^7\"\n")
        if let latched = variable.latchedValue { print("latched: \"\(latched)\"\n") }
        return true
    }

    /// Adds a command that sets a variable and gives it a flag (`Cvar_SetS_f`, `Cvar_SetU_f`, `Cvar_SetA_f`).
    ///
    /// The flag is added even when the value is refused, and is not reported as a modification, as in id's code.
    ///
    /// - Parameters:
    ///   - name: The command's name.
    ///   - flag: The flag to give.
    private mutating func addFlaggingSet(_ name: String, _ flag: ConsoleVariableFlags) {
        addCommand(name) { arguments, console throws(EngineError) in
            guard arguments.count == 3 else { return console.print("usage: \(name) <variable> <value>\n") }
            try console.set(arguments)
            console.variables.addFlags(flag, to: arguments[1])
        }
    }

    /// Sets a variable to the rest of the line, and creates it if need be (`Cvar_Set_f`).
    ///
    /// - Parameter arguments: The line, with the variable's name and one or more words.
    /// - Throws: ``EngineError`` when there are too many variables.
    private mutating func set(_ arguments: CommandArguments) throws(EngineError) {
        guard arguments.count >= 3 else { return print("usage: set <variable> <value>\n") }
        var value = ""
        var length = 0
        for index in 2..<arguments.count {
            // id counts each word one byte short and leaves out the spaces, so the limit is only approximate.
            let wordLength = max(0, arguments[index].unicodeScalars.count - 1)
            if length + wordLength >= CommandArguments.maximumCount - 2 { break }
            value += arguments[index] + (index < arguments.count - 1 ? " " : "")
            length += wordLength
        }
        try variables.set(arguments[1], to: value, by: .player)
    }

    /// Sets a variable to 1 if its whole part is 0, and to 0 otherwise (`Cvar_Toggle_f`).
    ///
    /// - Parameter arguments: The line, with the variable's name.
    /// - Throws: ``EngineError`` when there are too many variables.
    private mutating func toggle(_ arguments: CommandArguments) throws(EngineError) {
        guard arguments.count == 2 else { return print("usage: toggle <variable>\n") }
        let isOff = Int32(truncatingLikeX86: Double(variables.number(arguments[1]))) == 0
        try variables.set(arguments[1], to: isOff ? "1" : "0", by: .player)
    }

    /// Prints the variables with their flags, or those a pattern matches (`Cvar_List_f`).
    ///
    /// The total counts every variable, whatever the pattern.
    ///
    /// - Parameter arguments: The line, with an optional pattern.
    private mutating func listVariables(_ arguments: CommandArguments) {
        let letters: [(flag: ConsoleVariableFlags, letter: String)] = [
            (.serverInfo, "S"), (.userInfo, "U"), (.readOnly, "R"), (.initialisation, "I"), (.archive, "A"),
            (.latched, "L"), (.cheat, "C"),
        ]
        let pattern = WildcardPattern(arguments[1])
        let all = variables.all
        for variable in all where arguments.count < 2 || pattern.matches(variable.name) {
            let marks = letters.map { variable.flags.contains($0.flag) ? $0.letter : " " }.joined()
            print("\(marks) \(variable.name) \"\(variable.value)\"\n")
        }
        print("\n\(all.count) total cvars\n\(variables.slotCount) cvar indexes\n")
    }
}
