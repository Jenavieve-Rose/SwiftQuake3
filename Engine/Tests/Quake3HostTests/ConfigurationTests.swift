// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3Host
import Quake3TestSupport
import Testing

/// T1.8: the saved configuration reloads to the same state.
@Suite("Configuration")
struct ConfigurationTests {
    /// Runs lines in a console.
    ///
    /// - Parameters:
    ///   - text: The lines.
    ///   - console: The console.
    /// - Throws: ``EngineError`` from a command.
    private func run(_ text: String, in console: inout ConsoleReplay) throws {
        console.addCommandText(text + "\n")
        try console.executeCommandBuffer()
    }

    /// Runs a body with an empty folder, and removes the folder afterwards.
    ///
    /// - Parameter body: The work to do.
    /// - Throws: What the body or the file system throws.
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sq3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// Returns the variables a configuration saves, by name.
    ///
    /// - Parameter console: The console.
    /// - Returns: The values, with a value that waits for a restart instead of the current one.
    private func savedValues(of console: ConsoleReplay) -> [String: String] {
        let saved = console.variables.all.filter { $0.flags.contains(.archive) && $0.name != "cl_cdkey" }
        return Dictionary(uniqueKeysWithValues: saved.map { ($0.name, $0.latchedValue ?? $0.value) })
    }

    @Test("A saved file reloads to the same bindings and values")
    func roundTrip() throws {
        try withFolder { folder in
            var first = ConsoleReplay()
            try run("seta name \"^1Caf\u{E9} // player\"\nseta empty \"\"\nset unsaved 1", in: &first)
            try run("bind MOUSE1 +attack\nbind z \"+zoom;say a; say b\"\nbind SEMICOLON \"say ;\"", in: &first)
            try run("bind 0xf8 weapnext\nbind x nothing\nunbind x\ncom_zoneMegs 32", in: &first)
            first.saveConfiguration(in: folder)

            var second = ConsoleReplay()
            try run("bind q quit", in: &second)
            let data = try Data(contentsOf: folder.appending(path: Configuration.fileName))
            second.addScript(String(gameBytes: data), at: "q3config.cfg")
            try run("exec q3config.cfg", in: &second)
            #expect(second.bindings.all.map(\.key) == first.bindings.all.map(\.key))
            #expect(second.bindings.all.map(\.command) == first.bindings.all.map(\.command))
            #expect(savedValues(of: second) == savedValues(of: first))
            #expect(second.variables["unsaved"] == nil)
        }
    }

    @Test("Nothing is written until an archived variable or a binding changes")
    func savesOnlyChanges() throws {
        try withFolder { folder in
            let file = folder.appending(path: Configuration.fileName)
            var console = ConsoleReplay()
            console.variables.modifiedFlags = .userInfo
            let beforeChange = console.saveConfiguration(in: folder)
            #expect(!beforeChange && !FileManager.default.fileExists(atPath: file.path))
            console.bind(.space, to: "+moveup")
            let saves = [console.saveConfiguration(in: folder), console.saveConfiguration(in: folder)]
            #expect(saves == [true, false])
            #expect(console.variables.modifiedFlags == .userInfo)
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(files == [Configuration.fileName])
        }
    }

    @Test("A folder that can't be written to gives id's message")
    func reportsFailure() throws {
        var console = ConsoleReplay()
        console.bind(.space, to: "+moveup")
        let isSaved = console.saveConfiguration(in: URL(filePath: "/nonexistent/folder"))
        #expect(!isSaved)
        let rows = console.takeRows()
        #expect(rows == [["print", "Couldn't write q3config.cfg.\n"]])
    }

    @Test("A line too long to read back is left out with a warning")
    func skipsLongLines() throws {
        var variables = ConsoleVariables()
        try variables.register("long", defaultValue: String(repeating: "x", count: 1020), flags: .archive)
        try variables.register("short", defaultValue: "1", flags: .archive)
        let configuration = Configuration(bindings: KeyBindings(), variables: variables)
        #expect(configuration.omittedNames == ["long"])
        #expect(!configuration.text.contains("long") && configuration.text.contains("seta short \"1\"\n"))
    }
}
