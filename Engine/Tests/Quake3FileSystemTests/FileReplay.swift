// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// A console with game files that runs a `files-*` trace through the port and records what happens as rows.
///
/// The trace's `pak` and `loose` steps fill a ``Quake3TestSupport/TemporaryWorkspace``, whose location is taken
/// out of the rows, because the capture ran with relative paths.
///
/// ```swift
/// var replay = try FileReplay(trace)
/// for step in trace.steps { #expect(replay.run(step) == step.rows, "\(step)") }
/// ```
struct FileReplay: FileCommandContext {
    /// The variables that hold a folder's path.
    private static let pathVariables = ["fs_basepath", "fs_homepath", "fs_cdpath"]

    /// The console's command buffer.
    var commandBuffer = CommandBuffer()

    /// The built-in commands and those of the file system.
    var commands = CommandRegistry<FileReplay>()

    /// The console's variables.
    var variables = ConsoleVariables()

    /// The game's files, opened by the trace's `mount` step and, until then, the same folders without settings.
    private(set) var fileSystem: GameFileSystem

    /// The folders the trace's files are in.
    private let workspace: TemporaryWorkspace

    /// The open files, by the trace's slot numbers.
    private var slots: [Int: GameFileHandle] = [:]

    /// The rows recorded during the current step.
    private var rows: [[String]] = []

    /// The text printed since the last row.
    private var printed = ""

    /// Creates a console whose folders hold a trace's files.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws {
        workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "pak" || step.verb == "loose" {
            var contents = Data(Self.contents(step.field(1)))
            if step.verb == "pak" {
                var builder = ZipBuilder()
                for index in stride(from: 1, to: step.fields.count, by: 2) {
                    builder.add(step.field(index), Self.contents(step.field(index + 1)))
                }
                contents = builder.data
            }
            try workspace.write(contents, to: step.field(0))
        }
        fileSystem = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        registerVariableCommands()
        registerCommands()
        registerFileCommands()
        _ = fileSystem.takeNotices()
    }

    /// Returns the bytes a script's content stands for.
    ///
    /// - Parameter field: `=` and the text, or `*`, a count, a space and a text to repeat.
    /// - Returns: The bytes.
    private static func contents(_ field: String) -> [UInt8] {
        let text = String(field.dropFirst())
        guard field.hasPrefix("*") else { return text.gameBytes }
        let parts = text.split(separator: " ", maxSplits: 1)
        return String(repeating: String(parts[1]), count: Int(parts[0]) ?? 0).gameBytes
    }

    /// Keeps printed text for the next row, without the workspace's location or the port's own warnings.
    ///
    /// - Parameter text: The text.
    mutating func print(_ text: String) {
        if text.hasPrefix("WARNING: skipped an archive") { return }
        printed += text.replacing(String(gameBytes: workspace.root.path(percentEncoded: false).utf8), with: "")
    }

    /// Ignores text for developers, which the traces don't show.
    ///
    /// - Parameter text: The text.
    mutating func printDeveloper(_ text: String) {}

    /// Ignores a line for the server; the traces have none.
    ///
    /// - Parameter arguments: The line.
    mutating func forward(_ arguments: CommandArguments) {}

    /// Adds a row after the text printed so far.
    ///
    /// - Parameter row: The row's fields.
    private mutating func record(_ row: String...) {
        printFileNotices()
        if !printed.isEmpty { rows.append(["print", printed]) }
        printed = ""
        rows.append(row)
    }

    /// Runs one step of a trace.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows the port gives, or one row naming the step when its verb is unknown.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        do {
            let isKnown =
                if try runConsoleStep(step) { true } else if try runFileStep(step) { true } else {
                    try runHandleStep(step)
                }
            if !isKnown { record("unknown step", step.verb) }
        } catch {
            record("fatal", "\(error)")
        }
        printFileNotices()
        if !printed.isEmpty { rows.append(["print", printed]) }
        printed = ""
        defer { rows = [] }
        return rows
    }

    /// Opens the files of other folders.
    ///
    /// - Parameter folders: The folders.
    /// - Throws: `EngineError` when they hold no game.
    mutating func mount(_ folders: GameFolders) throws { fileSystem = try GameFileSystem(folders: folders) }

    /// Returns the text printed outside a step, and forgets it.
    ///
    /// - Returns: The text.
    mutating func takePrinted() -> String {
        defer { printed = "" }
        return printed
    }

    /// Runs a step of the console, or one that opens the files.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    /// - Throws: `EngineError` from a command or the file system.
    private mutating func runConsoleStep(_ step: ReferenceTrace.Step) throws -> Bool {
        switch step.verb {
        case "pak", "loose": break
        case "force":
            let isPath = Self.pathVariables.contains(step.field(0))
            let value = isPath ? workspace.root.appending(path: step.field(1)).path(percentEncoded: false) : nil
            try variables.set(step.field(0), to: value ?? step.field(1))
        case "now": try executeNow(step.field(0))
        case "run": try executeCommandBuffer()
        case "buffer": record("buffer", "\(commandBuffer.count) \(commandBuffer.waitFrames)")
        case "mount":
            let folders = try GameFolders(registeringIn: &variables, data: workspace.root, saved: workspace.root)
            fileSystem = try GameFileSystem(folders: folders)
            if let game = variables["fs_game"]?.value { try variables.register("fs_game", defaultValue: game) }
            _ = variables.takeModification(of: try variables.register("fs_game", defaultValue: ""))
        case "remount":
            let isRestarted = try restartFileSystemIfNeeded(checksumFeed: Int32(step.number(0)))
            record("restarted", isRestarted ? "yes" : "no")
        default: return false
        }
        return true
    }

    /// Runs a step that asks about whole files, lists or archives.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    /// - Throws: `MalformedDataError` from a damaged archive, or `EngineError` from a restart.
    private mutating func runFileStep(_ step: ReferenceTrace.Step) throws -> Bool {
        let path = step.field(0)
        switch step.verb {
        case "read":
            let bytes = try fileSystem.contents(of: path)
            if let bytes { record("contents", Self.summary(of: bytes)) } else { record("missing", "-1") }
        case "exists": record("exists", fileSystem.fileExists(at: path) ? "yes" : "no")
        case "written": record("exists", fileSystem.savedFileExists(at: path) ? "yes" : "no")
        case "save": fileSystem.save(step.field(1).gameBytes, to: path)
        case "inpak":
            let checksum = fileSystem.pureChecksum(ofArchiveWith: path)
            record("inpak", String(checksum.map { Int32(bitPattern: $0) } ?? -1))
        case "list":
            let names = fileSystem.listFiles(in: path, extension: step.field(1))
            for name in names { record("name", name) }
            record("count", String(names.count))
        case "mods":
            for mod in fileSystem.mods() {
                record("folder", mod.folder)
                record("title", mod.title)
            }
        case "pure": recordProtocolTexts()
        case "allow": try fileSystem.allowOnlyArchives(withChecksums: path)
        case "unreference":
            let references = ArchiveReferences(rawValue: UInt8(step.number(0)))
            fileSystem.forgetReferences(references.isEmpty ? .all : references)
        case "idpak": record("idpak", BaseGame.isIDArchive(path, ofGame: step.field(1)) ? "yes" : "no")
        default: return false
        }
        return true
    }

    /// Records every text that pure servers and clients exchange.
    private mutating func recordProtocolTexts() {
        record("loaded", fileSystem.archiveChecksums)
        record("loadednames", fileSystem.archiveNames)
        record("loadedpure", fileSystem.archivePureChecksums)
        record("referenced", fileSystem.neededArchiveChecksums)
        record("referencednames", fileSystem.neededArchiveNames)
        record("referencedpure", fileSystem.proofOfArchives)
        record("game", fileSystem.serverGameChecksum)
    }

    /// Runs a step that uses an open file.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    /// - Throws: `EngineError` from the file system.
    private mutating func runHandleStep(_ step: ReferenceTrace.Step) throws -> Bool {
        let slot = step.number(0)
        let handle = slots[slot] ?? GameFileHandle(rawValue: 0)
        switch step.verb {
        case "open":
            let mode = GameFileMode(rawValue: Int32(step.number(2))) ?? .reading
            let file = try fileSystem.open(step.field(1), for: mode)
            slots[slot] = file?.handle
            record("length", String(file?.length ?? -1))
            record("handle", file == nil ? "none" : "open")
        case "readsome":
            record("bytes", Self.summary(of: try fileSystem.read(upTo: step.number(1), from: handle)))
        case "writesome": record("written", String(try fileSystem.write(step.field(1).gameBytes, to: handle)))
        case "seek":
            let origin = GameFileOrigin(rawValue: Int32(step.number(2))) ?? .start
            record("seek", String(try fileSystem.seek(handle, to: step.number(1), from: origin)))
        case "tell": record("position", String(try fileSystem.position(in: handle)))
        case "close": fileSystem.close(handle)
        default: return false
        }
        return true
    }

    /// Returns the size and checksum of some bytes, and the bytes themselves when they are few.
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The text as the trace has it.
    private static func summary(of bytes: [UInt8]) -> String {
        let checksum = BlockChecksum.checksum(of: bytes).eightHexadecimalDigits
        let text = bytes.count < 64 ? String(gameBytes: bytes.prefix { $0 != 0 }) : ""
        return "\(bytes.count) \(checksum) \(text)"
    }
}
