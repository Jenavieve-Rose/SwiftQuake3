// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation

/// The commands on the program's command line, as in `+set fs_game mymod +map q3dm1` (`common.c`).
///
/// A plus sign outside quotes starts a command. Those that set variables are applied early, some before there
/// is a file system to read scripts from, and all of them run again after the configuration, so the command
/// line wins over saved values.
///
/// ```swift
/// var startup = StartupLine("+set dedicated 1 +map q3dm1")
/// try startup.setVariables(named: "fs_game", in: &host.variables)
/// let isSafe = startup.takeSafeMode()
/// let hasCommands = startup.addCommands(to: &host)
/// ```
public struct StartupLine: Equatable, Sendable {
    /// The most commands the line is split into (`MAX_CONSOLE_LINES`, `common.c`).
    ///
    /// The last one keeps the rest of the line, plus signs included.
    public static let maximumCount = 32

    /// The commands, of which the first is what comes before any plus sign and is often empty.
    public private(set) var lines: [String]

    /// Splits a command line (`Com_ParseCommandLine`).
    ///
    /// - Parameter text: The program's arguments, joined with spaces.
    public init(_ text: String) {
        var lines: [[UInt8]] = [[]]
        var isQuoted = false
        for byte in text.gameBytes {
            if byte == UInt8(ascii: "\"") { isQuoted.toggle() }
            let isLineBreak = byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
            let isSeparator = isLineBreak || (byte == UInt8(ascii: "+") && !isQuoted)
            if isSeparator, lines.count < Self.maximumCount {
                lines.append([])
            } else {
                lines[lines.count - 1].append(byte)
            }
        }
        self.lines = lines.map { String(gameBytes: $0) }
    }

    /// Applies the `set` commands (`Com_StartupVariable`).
    ///
    /// Only `set` in lower case counts, with one word as the value. The variable is marked as the player's, so
    /// the code that registers it later adds its own default as the reset value.
    ///
    /// ```swift
    /// try startup.setVariables(in: &host.variables)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The one variable to set, in its exact case, or `nil` for all of them.
    ///   - variables: The console's variables.
    /// - Throws: ``EngineError/fatal(_:)`` when there is no room for another variable.
    public func setVariables(
        named name: String? = nil, in variables: inout ConsoleVariables
    ) throws(EngineError) {
        for line in lines {
            let arguments = CommandArguments(tokenizing: line)
            guard arguments[0] == "set", name == nil || arguments[1] == name else { continue }
            try variables.set(arguments[1], to: arguments[2])
            try variables.register(arguments[1], defaultValue: "", flags: .userCreated)
        }
    }

    /// Looks for a request to start without the saved configuration, and removes it (`Com_SafeMode`).
    ///
    /// ```swift
    /// if !startup.takeSafeMode() { host.addCommandText("exec q3config.cfg\n") }
    /// ```
    ///
    /// - Returns: `true` if a command was `safe` or `cvar_restart`; otherwise, `false`.
    public mutating func takeSafeMode() -> Bool {
        let index = lines.firstIndex { line in
            let command = CommandArguments(tokenizing: line)[0]
            return command.matchesIgnoringCase("safe") || command.matchesIgnoringCase("cvar_restart")
        }
        guard let index else { return false }
        lines[index] = ""
        return true
    }

    /// Adds the commands to the command buffer (`Com_AddStartupCommands`).
    ///
    /// ```swift
    /// if !startup.addCommands(to: &host) { host.addCommandText("cinematic idlogo.RoQ\n") }
    /// ```
    ///
    /// - Parameter console: The console to run them.
    /// - Returns: `true` if there was a command other than `set` and its variants, in which case the intro
    ///   should not play; otherwise, `false`.
    public func addCommands(to console: inout some CommandContext) -> Bool {
        var hasCommands = false
        for line in lines where !line.isEmpty {
            if !line.lowercasedASCII.hasPrefix("set") { hasCommands = true }
            console.addCommandText(line)
            console.addCommandText("\n")
        }
        return hasCommands
    }
}
