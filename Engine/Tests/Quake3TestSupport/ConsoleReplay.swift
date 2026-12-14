// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation

/// A console that runs the steps of a ``ReferenceTrace`` through the port and records what happens as rows.
///
/// It stands where the engine will: it owns the command buffer, the commands, the variables, the bindings and
/// the console's edit line, and everything that would leave the console (text to print, commands for the
/// server) becomes a row in the format `Reference/id/main.c` writes. Text printed between two other rows makes
/// one row, as in the trace.
///
/// ```swift
/// var console = ConsoleReplay()
/// for step in trace.steps { #expect(console.run(step) == step.rows, "\(step)") }
/// ```
public struct ConsoleReplay: KeyCommandContext {
    /// The console's command buffer.
    public var commandBuffer = CommandBuffer()

    /// The built-in commands and those the trace registers.
    public var commands = CommandRegistry<ConsoleReplay>()

    /// The console's variables.
    public var variables = ConsoleVariables()

    /// The key bindings.
    public var bindings = KeyBindings()

    /// Which keys are down.
    public var keyStates = KeyStates()

    /// The line being edited.
    public var field = EditField(visibleWidth: 78)

    /// The lines entered before.
    public var history = CommandHistory(visibleWidth: 78)

    /// A Boolean value that indicates whether typed characters replace those under the cursor.
    public var isOverstriking = false

    /// The text a paste gives.
    var clipboard = ""

    /// The files `exec` can read, by path.
    private var files: [String: String] = [:]

    /// The rows recorded during the current step.
    private var rows: [[String]] = []

    /// The text printed since the last row.
    private var printed = ""

    /// Creates a console with the commands and variables id's has when a capture starts.
    public init() {
        registerVariableCommands()
        register("com_zoneMegs", value: "16", flags: [.latched, .archive])
        registerCommands()
        registerKeyCommands()
    }

    /// Keeps printed text for the next row.
    ///
    /// - Parameter text: The text.
    public mutating func print(_ text: String) { printed += text }

    /// Ignores text for developers, which the traces don't show.
    ///
    /// - Parameter text: The text.
    public mutating func printDeveloper(_ text: String) {}

    /// Returns a script that a `file` step or ``addScript(_:at:)`` made.
    ///
    /// - Parameter path: The script's path.
    /// - Returns: The text, or `nil` when there is none.
    public mutating func readScript(at path: String) -> String? { files[path] }

    /// Makes a script that `exec` can read.
    ///
    /// ```swift
    /// console.addScript("bind x quit\n", at: "autoexec.cfg")
    /// ```
    ///
    /// - Parameters:
    ///   - text: The script's text.
    ///   - path: Its path.
    public mutating func addScript(_ text: String, at path: String) { files[path] = text }

    /// Records a line meant for the game or the server.
    ///
    /// - Parameter arguments: The line.
    public mutating func forward(_ arguments: CommandArguments) {
        record(["forward", arguments.original])
    }

    /// Adds a row after the text printed so far.
    ///
    /// ```swift
    /// console.record(["buffer", "0 0"])
    /// ```
    ///
    /// - Parameter row: The row's fields.
    public mutating func record(_ row: [String]) {
        if !printed.isEmpty { rows.append(["print", printed]) }
        printed = ""
        rows.append(row)
    }

    /// Returns the rows recorded since the last call, and starts over.
    ///
    /// ```swift
    /// let rows = console.takeRows()
    /// ```
    ///
    /// - Returns: The rows, ending with any text printed last.
    public mutating func takeRows() -> [[String]] {
        printVariableNotices()
        if !printed.isEmpty { rows.append(["print", printed]) }
        printed = ""
        defer { rows = [] }
        return rows
    }

    /// Runs one step of a trace.
    ///
    /// An ``EngineError`` becomes a `fatal` row, and sets `com_errorMessage` as id's `Com_Error` does.
    ///
    /// ```swift
    /// let rows = console.run(step)
    /// ```
    ///
    /// - Parameter step: A console, variable, key or edit-field step.
    /// - Returns: The rows the port gives, or one row naming the step when its verb is unknown.
    public mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        attempt { console throws(EngineError) in
            // Not joined with ||, which would lose the error's type.
            if try console.runBufferStep(step) { return }
            if try console.runVariableStep(step) { return }
            if console.runKeyStep(step) || console.runFieldStep(step) { return }
            console.record(["unknown step", step.verb])
        }
        return takeRows()
    }

    /// Runs part of a step and records an error as id's console does.
    ///
    /// ```swift
    /// console.attempt { console throws(EngineError) in try console.executeCommandBuffer() }
    /// ```
    ///
    /// - Parameter body: The work to do on this console.
    public mutating func attempt(_ body: (inout ConsoleReplay) throws(EngineError) -> Void) {
        do {
            try body(&self)
        } catch {
            _ = try? variables.set("com_errorMessage", to: error.message)
            record(["fatal", error.message])
        }
    }

    /// Registers a variable, which the trace never does beyond the limit by this route.
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its value.
    ///   - flags: Its flags.
    private mutating func register(_ name: String, value: String, flags: ConsoleVariableFlags) {
        _ = try? variables.register(name, defaultValue: value, flags: flags)
    }

    /// Runs a step of the command buffer or the registry.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    /// - Throws: ``EngineError`` from a command.
    private mutating func runBufferStep(_ step: ReferenceTrace.Step) throws(EngineError) -> Bool {
        let repeated = String(repeating: step.field(1), count: max(0, step.number(0)))
        switch step.verb {
        case "add": addCommandText(step.field(0))
        case "insert": insertCommandText(step.field(0))
        case "now": try executeNow(step.field(0))
        case "addrepeated": addCommandText(repeated)
        case "insertrepeated": insertCommandText(repeated)
        case "nowrepeated": try executeNow(repeated)
        case "run": try executeCommandBuffer()
        case "buffer": record(["buffer", "\(commandBuffer.count) \(commandBuffer.waitFrames)"])
        case "command":
            addCommand(step.field(0)) { arguments, console in
                console.record(["probe", String(arguments.count)] + arguments.tokens)
            }
        case "placeholder": commands.addPlaceholder(step.field(0))
        case "remove": commands.remove(step.field(0))
        case "file": files[step.field(0)] = step.field(1)
        default: return false
        }
        return true
    }

    /// Runs a step that reads or changes variables directly.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    /// - Throws: ``EngineError`` when there are too many variables.
    private mutating func runVariableStep(_ step: ReferenceTrace.Step) throws(EngineError) -> Bool {
        let name = step.field(0)
        switch step.verb {
        case "get":
            let flags = ConsoleVariableFlags(rawValue: UInt32(step.number(2)))
            try variables.register(name, defaultValue: step.field(1), flags: flags)
        case "force": try variables.set(name, to: step.field(1))
        case "user": try variables.set(name, to: step.field(1), by: .player)
        case "number": try variables.set(name, to: step.field(1).floatPrefix)
        case "resetcheats": variables.resetCheats()
        case "fill":
            for index in 0..<step.number(0) { try variables.register("fill\(index)", defaultValue: "0") }
        case "var": recordVariable(name)
        case "modified":
            record(["modified", String(variables.modifiedFlags.rawValue)])
            variables.modifiedFlags = []
        case "info", "biginfo":
            let flags = ConsoleVariableFlags(rawValue: UInt32(step.number(0)))
            let info = variables.infoString(of: flags, size: step.verb == "info" ? .standard : .big)
            printVariableNotices()
            record([step.verb, info.text])
        default: return false
        }
        return true
    }

    /// Records everything about a variable.
    ///
    /// - Parameter name: The variable's name, in any case.
    private mutating func recordVariable(_ name: String) {
        printVariableNotices()
        guard let variable = variables[name] else {
            record(["variable", "missing"])
            return
        }
        record([
            "variable", variable.name, variable.value, variable.resetValue, variable.latchedValue ?? "-",
            String(variable.flags.rawValue), variable.isModified ? "1" : "0", String(variable.modificationCount),
            variable.number.bitPattern.eightHexadecimalDigits, String(variable.integer),
        ])
    }
}
