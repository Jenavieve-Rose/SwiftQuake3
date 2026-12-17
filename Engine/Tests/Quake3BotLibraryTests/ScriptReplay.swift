// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The port's script reader, precompiler, structure reader and library variables, run by the steps of a capture
/// and written as the rows `Reference/id/bots_script.c` writes for id's.
///
/// Each verb calls the part of the port that stands for the id function the capture's verb calls. What the port
/// reports becomes a `print` row before the next row and at the end of each step, as the harness's `FlushPrints`
/// does with what id prints. The ops of `pssteps` and `pcsteps` are in `ScriptReplay+Steps.swift`.
///
/// ```swift
/// var replay = ScriptReplay(files: files)
/// for step in trace.steps where step.verb != "mount" { #expect(replay.run(step) == step.rows) }
/// ```
struct ScriptReplay {
    /// The precompiler, which holds the global defines, the source handles and the base folder.
    var precompiler: Precompiler

    /// The library's variables.
    var variables = LibraryVariables()

    /// The rows of the step being run.
    var rows: [[String]] = []

    /// The text reported since the last row, with id's prefixes.
    var printed = ""

    /// Creates a replay that reads scripts from some game files.
    ///
    /// - Parameter files: The game files.
    init(files: GameFileSystem) {
        precompiler = Precompiler(environment: ScriptEnvironment(files: files))
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        rows = []
        if !runPrecompilerStep(step) && !runScriptStep(step) {
            runVariableStep(step)
        }
        report(precompiler.takeMessages())
        flush()
        return rows
    }

    /// Runs a step that reaches the precompiler.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the precompiler; otherwise, `false`.
    private mutating func runPrecompilerStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "botclock":
            let seconds = Int64(step.field(0)) ?? 0
            precompiler.environment.clock = { seconds }
        case "pcdefine": write("define", Self.flag(precompiler.addGlobalDefine(step.field(0))))
        case "pcclear": precompiler.removeAllGlobalDefines()
        case "pcbase": precompiler.environment.baseFolder = step.fields.isEmpty ? "" : step.field(0)
        case "pcload": write("handle", String(precompiler.loadSourceHandle(step.field(0))))
        case "pcread": readHandle(Int32(step.number(0)), count: step.number(1))
        case "pcline":
            let place = precompiler.sourceFileAndLine(handle: Int32(step.number(0)))
            write("file", Self.flag(place != nil), place?.name ?? "", String(place?.line ?? -1))
        case "pcfree": write("free", Self.flag(precompiler.freeSourceHandle(Int32(step.number(0)))))
        case "pccheck": precompiler.checkOpenSourceHandles()
        case "pcsource":
            var source = precompiler.loadSource(step.field(0))
            if step.fields.count > 2 && step.field(2) == "builtins" { source?.addBuiltinDefines() }
            read(source, count: step.number(1))
        case "pcmemory":
            read(precompiler.loadSource(memory: step.field(2).gameBytes, name: step.field(0)), count: step.number(1))
        case "pcsteps": runSourceSteps(step)
        case "pcstruct": readStructures(precompiler.loadSource(step.field(0)), count: step.number(1))
        default: return false
        }
        return true
    }

    /// Runs a step that reaches the script reader alone.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the script reader; otherwise, `false`.
    private mutating func runScriptStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "psmemory":
            var lexer = ScriptLexer(memory: step.field(2).gameBytes, name: "memory")
            lexer.flags = ScriptFlags(rawValue: Int32(step.number(0)))
            read(lexer, count: step.number(1))
        case "psfile": read(precompiler.environment.loadScript(step.field(0)), count: step.number(1))
        case "pssteps": runScriptSteps(step)
        default: return false
        }
        return true
    }

    /// Runs a step that reaches the library's variables.
    ///
    /// - Parameter step: The step.
    private mutating func runVariableStep(_ step: ReferenceTrace.Step) {
        switch step.verb {
        case "libvarset": variables.set(step.field(0), to: step.field(1))
        case "libvar":
            _ = variables.variable(step.field(0), default: step.field(1))
            writeVariable("libvar", step.field(0))
        case "libvarget": writeVariable("libvarget", step.field(0))
        case "libvarnotmod": variables.setNotModified(step.field(0))
        case "libvarclear": variables.removeAll()
        default: break
        }
    }

    /// Reads tokens from a source opened by handle, until a read fails or `count` reads (`PC_ReadTokenHandle`).
    ///
    /// - Parameters:
    ///   - handle: The handle, which may name no source.
    ///   - count: The most reads.
    private mutating func readHandle(_ handle: Int32, count: Int) {
        var isRead = true
        var index = 0
        while isRead && index < count {
            let result = precompiler.readToken(handle: handle)
            report(precompiler.takeMessages())
            isRead = result?.isRead ?? false
            let token = result?.token
            write(
                "token", Self.flag(isRead), String(token?.kind.rawValue ?? 0), String(token?.subtype ?? 0),
                String(token?.integerValue ?? 0), (token?.floatValue ?? 0).bitPattern.eightHexadecimalDigits,
                token?.text ?? "")
            index += 1
        }
    }

    /// Reads tokens from a source until a read fails or `count` reads, then writes where it is
    /// (`LoadSourceFile`, `PC_ReadToken`).
    ///
    /// - Parameters:
    ///   - source: The source, or `nil` if it couldn't be loaded.
    ///   - count: The most reads.
    private mutating func read(_ source: PrecompilerSource?, count: Int) {
        write("source", Self.flag(source != nil))
        guard var source else { return }
        var isRead = true
        var index = 0
        while isRead && index < count {
            var token = ScriptToken()
            isRead = source.readToken(into: &token)
            report(source.takeMessages())
            writeToken(isRead, token)
            index += 1
        }
        write("at", source.scriptName, String(source.line))
    }

    /// Reads tokens from a script until a read fails or `count` reads, then writes whether it is at its end
    /// (`PS_ReadToken`, `EndOfScript`).
    ///
    /// - Parameters:
    ///   - script: The script, or `nil` if it couldn't be loaded.
    ///   - count: The most reads.
    private mutating func read(_ script: ScriptLexer?, count: Int) {
        write("script", Self.flag(script != nil))
        guard var script else { return }
        var isRead = true
        var index = 0
        while isRead && index < count {
            var token = ScriptToken()
            isRead = script.readToken(into: &token)
            report(script.takeMessages())
            writeToken(isRead, token)
            index += 1
        }
        write("end", Self.flag(script.isAtEnd), String(script.line))
    }

    /// Writes a library variable as `WriteVariable` in `bots_script.c` does.
    ///
    /// - Parameters:
    ///   - label: The row's label.
    ///   - name: The variable's name.
    private mutating func writeVariable(_ label: String, _ name: String) {
        write(
            label, Self.flag(variables.variable(name) != nil), variables.text(of: name),
            variables.value(of: name).bitPattern.eightHexadecimalDigits, Self.flag(variables.isModified(name)))
    }

    /// Writes a token with everything the precompiler keeps of it (`WriteToken`).
    ///
    /// - Parameters:
    ///   - isRead: Whether the read that gave the token succeeded.
    ///   - token: The token.
    mutating func writeToken(_ isRead: Bool, _ token: ScriptToken) {
        write(
            "token", Self.flag(isRead), String(token.kind.rawValue), String(token.subtype),
            String(token.integerValue), Self.bits(of: token.floatValue), String(token.line),
            String(token.linesCrossed), String(token.whitespaceLength), token.text)
    }

    /// Keeps what the port reported, with id's prefixes, for the next row.
    ///
    /// - Parameter messages: The messages.
    mutating func report(_ messages: [ScriptMessage]) {
        printed += messages.map(\.consoleText).joined()
    }

    /// Writes a row after what was reported so far.
    ///
    /// - Parameter fields: The row's fields.
    mutating func write(_ fields: String...) {
        flush()
        rows.append(fields)
    }

    /// Writes what was reported as a `print` row, if anything was (`FlushPrints`).
    mutating func flush() {
        if !printed.isEmpty { rows.append(["print", printed]) }
        printed = ""
    }

    /// Returns `1` for `true` and `0` for `false`, as C writes a truth value.
    ///
    /// - Parameter value: The truth value.
    /// - Returns: The digit.
    static func flag(_ value: Bool) -> String { value ? "1" : "0" }

    /// Returns a double's bits as sixteen hexadecimal digits, as `%016llx` writes them.
    ///
    /// - Parameter value: The value.
    /// - Returns: The digits.
    static func bits(of value: Double) -> String {
        let pattern = value.bitPattern
        return UInt32(truncatingIfNeeded: pattern >> 32).eightHexadecimalDigits
            + UInt32(truncatingIfNeeded: pattern).eightHexadecimalDigits
    }
}
