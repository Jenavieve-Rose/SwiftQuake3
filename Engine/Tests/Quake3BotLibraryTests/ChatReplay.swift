// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing
@testable import Quake3BotLibrary

/// The port's chat code, run by the steps of a capture and written as the rows `Reference/id/bots_chat.c` writes
/// for id's (`be_ai_chat.c`).
///
/// Each verb calls the library's function that stands for the id function the capture's verb calls. What the
/// library prints becomes a `print` row before the next row and at the end of each step, with id's prefixes, as the
/// harness's `FlushPrints` does; a command the library runs for a bot is a `command <client>` row. The rows that
/// show what the library holds are in `ChatReplay+Rows.swift`.
///
/// ```swift
/// var replay = ChatReplay(files: files)
/// for step in trace.steps where step.verb != "mount" { #expect(replay.run(step) == step.rows) }
/// ```
struct ChatReplay {
    /// The library under test.
    var library: BotLibrary

    /// The world the library prints to.
    let world = RecordingBotImport()

    /// How many of the world's prints are already in a row.
    var reportedCount = 0

    /// How many of the world's commands are already in a row.
    var commandCount = 0

    /// The match of the last `chatmatch`, which `chatvariable` reads.
    var lastMatch = ChatMatch()

    /// The rows of the step being run.
    var rows: [[String]] = []

    /// Creates a replay whose library reads from some game files.
    ///
    /// - Parameter files: The game files.
    init(files: GameFileSystem) {
        library = BotLibrary(files: files)
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        rows = []
        switch step.verb {
        case "botrandom": library.random = WindowsRandom(seed: UInt32(step.field(0)) ?? 0)
        case "botvar": library.setVariable(step.field(0), to: step.field(1))
        case "chatsetup": write("setup", String(library.setUpChat(world: world).rawValue))
        case "chatshutdown": library.shutDownChat(world: world)
        case "chatdump": writeDump()
        case "chatdeveloper": library.developer = Self.integer(step.field(0))
        case "chattime": library.areaTime = IntelligenceReplay.float(step.field(0))
        default:
            if !runStateStep(step) && !runConsoleStep(step) && !runTextStep(step) { runLineStep(step) }
        }
        flush()
        return rows
    }

    /// Runs a step that allocates, frees, loads or names a chat state.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb is one of these; otherwise, `false`.
    private mutating func runStateStep(_ step: ReferenceTrace.Step) -> Bool {
        let handle = Self.handle(step.field(0))
        switch step.verb {
        case "chatalloc": write("handle", String(library.allocateChatState()?.rawValue ?? 0))
        case "chatfree": library.freeChatState(handle, world: world)
        case "chatfile":
            let status = library.loadChatFile(handle, file: step.field(1), name: step.field(2), world: world)
            write("load", String(status.rawValue))
        case "chatchat": writeChat(of: step.field(0))
        case "chatgender":
            library.setChatGender(
                handle, ChatGender(rawValue: Self.integer(step.field(1))) ?? .genderless, world: world)
        case "chatname":
            library.setChatName(handle, name: step.field(1), client: Self.integer(step.field(2)), world: world)
        default: return false
        }
        return true
    }

    /// Runs a step of the console queues.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the queues; otherwise, `false`.
    private mutating func runConsoleStep(_ step: ReferenceTrace.Step) -> Bool {
        let handle = Self.handle(step.field(0))
        switch step.verb {
        case "chatqueue":
            library.queueConsoleMessage(handle, type: Self.integer(step.field(1)), text: step.field(2), world: world)
        case "chatremove": library.removeConsoleMessage(handle, message: Self.integer(step.field(1)), world: world)
        case "chatnext":
            let message = library.nextConsoleMessage(handle, world: world)
            write(
                "next", String(message?.handle ?? 0), String(message?.handle ?? 0),
                (message?.time ?? 0).bitPattern.eightHexadecimalDigits, String(message?.type ?? 0), message?.text ?? "")
        case "chatcount": write("count", String(library.consoleMessageCount(handle, world: world)))
        default: return false
        }
        return true
    }

    /// Runs a step that matches, replaces or searches text.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb is one of these; otherwise, `false`.
    private mutating func runTextStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "chatmatch":
            lastMatch = ChatMatch()
            let found = library.findMatch(step.field(1), in: &lastMatch, context: Self.context(step.field(0)))
            writeMatch(found: found)
        case "chatvariable":
            let bytes = library.matchVariableBytes(
                lastMatch, Self.integer(step.field(0)), capacity: Int(Self.integer(step.field(1))), world: world)
            write("text", Self.buffer(overlaidWith: bytes))
        case "chatsyn":
            var buffer = Array(step.field(1).gameBytes.prefix(1023)) + [0]
            library.replaceSynonyms(in: &buffer, context: Self.context(step.field(0)))
            write("text", String(gameBytes: ChatText.string(Array(buffer))))
        case "chatunify":
            var buffer = Array(step.field(0).gameBytes.prefix(1023)) + [0]
            BotLibrary.unifyWhiteSpaces(in: &buffer)
            write("text", String(gameBytes: ChatText.string(buffer)))
        case "chatcontains":
            let found = BotLibrary.stringContains(
                step.field(1), step.field(2), caseSensitive: Self.integer(step.field(0)) != 0)
            write("contains", String(found))
        default: return false
        }
        return true
    }

    /// Runs a step that builds, measures, sends or takes a bot's line.
    ///
    /// - Parameter step: The step.
    private mutating func runLineStep(_ step: ReferenceTrace.Step) {
        let handle = Self.handle(step.field(0))
        if ["chatinitial", "chatnum"].contains(step.verb), let index = Self.stateIndex(step.field(0)),
            let state = library.chat.states[index], state.chat == nil
        {
            write("nochat", step.field(0))
            return
        }
        switch step.verb {
        case "chatinitial":
            let variables = (3..<11).map { Self.variable(step.field($0)) }
            library.initialChat(
                handle, kind: step.field(1), context: Self.integer(step.field(2)), variables: variables, world: world)
            writeMessage(of: step.field(0))
        case "chatnum": write("count", String(library.initialChatCount(handle, kind: step.field(1), world: world)))
        case "chatreply":
            let variables = (4..<12).map { Self.variable(step.field($0)) }
            let found = library.replyChat(
                handle, to: step.field(1), matchContext: Self.integer(step.field(2)),
                variableContext: Self.integer(step.field(3)), variables: variables, world: world)
            write("reply", found ? "1" : "0")
            writeMessage(of: step.field(0))
        case "chatlength": write("length", String(library.chatLength(handle, world: world)))
        case "chatenter":
            let destination = ChatDestination(rawValue: Self.integer(step.field(2))) ?? .all
            library.enterChat(handle, client: Self.integer(step.field(1)), destination: destination, world: world)
            writeCommands()
        case "chatget":
            let bytes = library.takeChatMessage(handle, capacity: Int(Self.integer(step.field(1))), world: world)
            write("text", Self.buffer(overlaidWith: bytes ?? []))
        default: Issue.record("unknown verb \(step.verb)")
        }
    }

    /// Writes a row after what was printed so far.
    ///
    /// - Parameter fields: The row's fields.
    mutating func write(_ fields: String...) {
        flush()
        rows.append(fields)
    }

    /// Writes the commands the library ran since the last time, each as a `command <client>` row (`ClientCommand`
    /// in `Reference/id/bots.c`).
    mutating func writeCommands() {
        for command in world.commands[commandCount...] { write("command \(command.client)", command.text) }
        commandCount = world.commands.count
    }

    /// Writes what the library printed since the last row as a `print` row with id's prefixes, if it printed
    /// anything (`FlushPrints`).
    mutating func flush() {
        let printed = world.prints[reportedCount...].map { $0.kind.consolePrefix + $0.text }.joined()
        reportedCount = world.prints.count
        if !printed.isEmpty { rows.append(["print", printed]) }
    }
}
