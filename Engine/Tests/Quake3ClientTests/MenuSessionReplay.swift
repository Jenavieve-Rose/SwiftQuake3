// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM
import Testing

@testable import Quake3Client

/// Plays a ``MenuSession`` through a fresh client and returns everything the client did, line by line.
///
/// The client is the one ``ClientReplay`` makes, with the recording renderer and sound system writing to one
/// ``CallRecording``, and `vm_ui` set to choose the user interface: 0 the native port, 1 the bytecode. The lines
/// are, in order: each step's description, then each render and sound call it made, each line it printed on the
/// console, and the error that stopped it, if one did; after the last step, every variable, every binding and the
/// commands still queued. The same session through both user interfaces must give the same lines.
///
/// ```swift
/// let bytecode = try MenuSessionReplay(files: files, isNative: false).play(session)
/// let native = try MenuSessionReplay(files: files, isNative: true).play(session)
/// #expect(native == bytecode)
/// ```
final class MenuSessionReplay {
    /// The client the session plays through.
    let client: GameClient

    /// The renderer's and the sound system's calls, in the order they were made.
    let recording = CallRecording()

    /// The lines so far.
    private var lines: [String] = []

    /// Creates a client for a session.
    ///
    /// - Parameters:
    ///   - files: The game's files.
    ///   - isNative: Whether the client runs the native user interface (`vm_ui 0`) rather than the bytecode
    ///     (`vm_ui 1`).
    /// - Throws: `EngineError` when a variable can't be made.
    init(files: GameFileSystem, isNative: Bool) throws {
        var variables = ConsoleVariables()
        for (name, value, flags) in ClientReplay.hostVariables {
            try variables.register(name, defaultValue: value, flags: flags)
        }
        try variables.set("vm_ui", to: isNative ? "0" : "1")
        client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: recording),
            sound: RecordingSoundSystem(files: files, recording: recording), variables: variables)
        client.shell.registerVariableCommands()
        client.shell.registerCommands()
        client.shell.registerKeyCommands()
        client.shell.registerFileCommands()
    }

    /// Starts the client and plays a session's steps.
    ///
    /// A step that stops with an error records it and the session goes on: the client does not recover, because
    /// recovering asks for the main menu.
    ///
    /// - Parameter session: The session.
    /// - Returns: The lines.
    func play(_ session: MenuSession) -> [String] {
        lines = []
        perform("start") { client throws(EngineError) in try client.start() }
        for step in session.steps { perform(step) }
        recordState()
        return lines
    }

    /// Records, after the last step, every console variable but `vm_ui` with its value and latched value, every
    /// key binding, and the commands left in the buffer, so what the menus set is compared too.
    private func recordState() {
        let variables = client.variables.all.filter { $0.name != "vm_ui" }.sorted { $0.name < $1.name }
        lines += variables.map { "variable\t\($0.name)\t\($0.value)\t\($0.latchedValue ?? "-")" }
        lines += client.bindings.all.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "binding\t\($0.key.rawValue)\t\($0.command)" }
        var buffer = client.commandBuffer
        while let line = buffer.nextLine() { lines.append("pending\t\(line)") }
    }

    /// Plays one step.
    ///
    /// - Parameter step: The step.
    private func perform(_ step: MenuSessionStep) {
        perform(step.description) { client throws(EngineError) in
            switch step {
            case .frame(let milliseconds, let count):
                for _ in 0..<max(count, 1) {
                    try client.shell.executeCommandBuffer()
                    try client.runFrame(milliseconds: milliseconds)
                }
            case .key(let key, let isDown):
                try client.keyEvent(key, isDown: isDown, time: UInt32(bitPattern: client.realTime))
            case .character(let character): try client.characterEvent(character)
            case .mouse(let x, let y): try client.mouseEvent(x: x, y: y)
            case .console(let line):
                client.shell.addCommandText(line + "\n")
                try client.shell.executeCommandBuffer()
            case .menu(let menu): try client.callUserInterface(.setActiveMenu, menu)
            case .catchers(let bits): client.keyCatchers = KeyCatchers(rawValue: bits)
            case .connection(let state): client.state = state
            case .connecting(let server, let packets, let message, let news):
                client.serverName = server
                client.connection.connectPacketCount = packets
                client.connection.serverMessage = message
                client.updateInformation = news
            case .export(let number, let arguments):
                let answer = try client.callModule(.userInterface, number, arguments)
                self.lines.append("answer\t\(answer)")
            case .variable(let name, let value): try client.variables.set(name, to: value)
            case .configurationString(let index, let text): _ = try client.level.gameState.set(index, to: text)
            }
        }
    }

    /// Runs a step's work and records its heading, its calls, its console text and its error.
    ///
    /// - Parameters:
    ///   - heading: The step's description.
    ///   - work: The work, given the client.
    private func perform(_ heading: String, _ work: (GameClient) throws(EngineError) -> Void) {
        lines.append("step\t\(heading)")
        var failure: String?
        do throws(EngineError) {
            try work(client)
        } catch {
            failure = error.message
        }
        lines += recording.takeLines().map { "call\t\($0)" }
        let output = client.takeOutput().split(separator: "\n").filter { !Self.isLoaderLine($0) }
        lines += output.map { "print\t\($0)" }
        lines.append("keycatchers\t\(client.keyCatchers.rawValue)")
        if let failure { lines.append("error\t\(failure)") }
    }

    /// Returns `true` if a console line is the bytecode loader's rather than the module's; otherwise, `false`.
    ///
    /// Loading `vm/ui.qvm` prints what the loader did, which the native module has no part of.
    ///
    /// - Parameter line: The line.
    /// - Returns: Whether the loader printed it.
    private static func isLoaderLine(_ line: Substring) -> Bool { line.hasPrefix("Loading vm file ") }

    /// Returns where two sessions' lines first differ, or `nil` when they are the same, for a failure message.
    ///
    /// - Parameters:
    ///   - native: The native user interface's lines.
    ///   - bytecode: The bytecode's lines.
    /// - Returns: The first different line of each with the line number, or the first extra line.
    static func firstDifference(_ native: [String], _ bytecode: [String]) -> String? {
        guard native != bytecode else { return nil }
        guard let index = native.indices.first(where: { $0 < bytecode.count && native[$0] != bytecode[$0] }) else {
            return "native has \(native.count) lines, bytecode \(bytecode.count): "
                + "\(native.dropFirst(bytecode.count).first ?? "") \(bytecode.dropFirst(native.count).first ?? "")"
        }
        let context = bytecode[max(0, index - 3)..<index].joined(separator: " | ")
        return "line \(index) after [\(context)]: native \(native[index]), bytecode \(bytecode[index])"
    }
}
