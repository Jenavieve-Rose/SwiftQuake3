// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests of the game's system calls for the console, files and the server, each made through bytecode (7.3).
@Suite("Game bridge")
struct GameBridgeTests {
    @Test("Text is printed, and an error from the game ends the call")
    func printing() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        try harness.call(.print, try harness.write("hello\n", at: 0x1000))
        #expect(harness.bridge.takeOutput() == "hello\n")
        try harness.write("boom", at: 0x1000)
        #expect(harness.failure(of: GameImport.error.rawValue, [0x1000]) == .host(.drop("boom")))
        #expect(try harness.call(.milliseconds) == 0)
    }

    @Test("A registered variable fills the module's copy, and an update copies only a change")
    func variables() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        let copy: Int32 = 0x1000
        try harness.write("g_test", at: 0x2000)
        try harness.write("7.5", at: 0x2100)
        try harness.call(.registerVariable, copy, 0x2000, 0x2100, 0)
        let variable = try #require(harness.bridge.variables["g_test"])
        #expect(
            harness.machine.memory.readInt32(at: copy)
                == Int32(try #require(harness.bridge.variables.handle(of: "g_test")).rawValue))
        #expect(harness.machine.memory.readInt32(at: copy + 4) == Int32(variable.modificationCount))
        #expect(VMArithmetic.float(harness.machine.memory.readInt32(at: copy + 8)) == 7.5)
        #expect(harness.machine.memory.readInt32(at: copy + 12) == 7)
        #expect(try harness.text(at: copy + 16) == "7.5")

        try harness.write("12", at: 0x2100)
        try harness.call(.setVariable, 0x2000, 0x2100)
        harness.machine.memory.writeInt32(0x4141_4141, at: copy + 16)
        try harness.call(.updateVariable, copy)
        #expect(try harness.text(at: copy + 16) == "12")
        #expect(harness.machine.memory.readInt32(at: copy + 12) == 12)
        // Nothing changed since, so nothing is copied.
        harness.machine.memory.writeInt32(0x4141_4141, at: copy + 16)
        try harness.call(.updateVariable, copy)
        #expect(harness.machine.memory.readInt32(at: copy + 16) == 0x4141_4141)

        #expect(try harness.call(.variableInteger, 0x2000) == 12)
        try harness.write("sv_hostname", at: 0x2000)
        try harness.call(.variableText, 0x2000, 0x3000, 3)
        #expect(try harness.text(at: 0x3000) == "no")
        // A module may register without a copy.
        try harness.write("g_other", at: 0x2000)
        try harness.call(.registerVariable, 0, 0x2000, 0x2100, 0)
        #expect(harness.bridge.variables.string("g_other") == "12")

        harness.machine.memory.writeInt32(5000, at: copy)
        let reason = harness.failure(of: GameImport.updateVariable.rawValue, [copy])
        #expect(reason == .host(.drop("Cvar_Update: handle out of range")))
    }

    @Test("The command's words are read one at a time, and commands go to the console")
    func commands() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.arguments = CommandArguments(tokenizing: "say hello there")
        #expect(try harness.call(.argumentCount) == 3)
        try harness.call(.argument, 1, 0x1000, 64)
        #expect(try harness.text(at: 0x1000) == "hello")
        try harness.call(.argument, 7, 0x1000, 64)
        #expect(try harness.text(at: 0x1000) == "")

        try harness.call(.consoleCommand, 2, try harness.write("map q3dm1\n", at: 0x2000))
        try harness.call(.consoleCommand, 0, try harness.write("quit\n", at: 0x2000))
        #expect(
            harness.bridge.takeConsoleCommands() == [
                ConsoleCommand(timing: .append, text: "map q3dm1\n"), ConsoleCommand(timing: .now, text: "quit\n"),
            ])
        let reason = harness.failure(of: GameImport.consoleCommand.rawValue, [3, 0x2000])
        #expect(reason == .host(.fatal("Cbuf_ExecuteText: bad exec_when")))
    }

    @Test("The time is local, in C's nine fields, and vectors snap to the even whole number")
    func timeAndVectors() throws {
        let date = Date(timeIntervalSince1970: 1_000_000_000)
        var harness = try BridgeHarness(
            workspace: TemporaryWorkspace(),
            environment: ServerEnvironment(milliseconds: { 1234 }, now: { date }, checksumFeed: { 0 }))
        #expect(try harness.call(.milliseconds) == 1234)
        #expect(try harness.call(.realTime, 0) == 1_000_000_000)
        #expect(try harness.call(.realTime, 0x1000) == 1_000_000_000)
        let parts = Calendar.current.dateComponents([.second, .minute, .hour, .day, .month, .year], from: date)
        let fields = (0..<6).map { harness.machine.memory.readInt32(at: 0x1000 + 4 * Int32($0)) }
        #expect(
            fields.map(Int.init) == [
                parts.second ?? -1, parts.minute ?? -1, parts.hour ?? -1, parts.day ?? -1, (parts.month ?? 0) - 1,
                (parts.year ?? 0) - 1900,
            ])

        try harness.machine.memory.writeVector(Vector3(1.5, 2.5, -0.5), at: VMAddress(rawValue: 0x2000))
        try harness.call(.snapVector, 0x2000)
        #expect(try harness.machine.memory.vector(at: VMAddress(rawValue: 0x2000)) == Vector3(2, 2, 0))
    }

    @Test("Files are opened, read, sought, written and listed by handle")
    func files() throws {
        let workspace = try TemporaryWorkspace()
        var harness = try BridgeHarness(workspace: workspace)
        try harness.write("scripts/one.txt", at: 0x2000)
        #expect(try harness.call(.openFile, 0x2000, 0x1000, 0) == 3)
        let handle = harness.machine.memory.readInt32(at: 0x1000)
        #expect(handle > 0)
        try harness.call(.readFile, 0x3000, 3, handle)
        #expect(try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x3000), count: 3) == Array("one".utf8))
        #expect(try harness.call(.seekFile, handle, 1, 2) == 0)
        try harness.call(.readFile, 0x3000, 2, handle)
        #expect(try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x3000), count: 2) == Array("ne".utf8))
        try harness.call(.closeFile, handle)

        try harness.write("scripts/none.txt", at: 0x2000)
        #expect(try harness.call(.openFile, 0x2000, 0x1000, 0) == -1)
        #expect(harness.machine.memory.readInt32(at: 0x1000) == 0)
        #expect(
            harness.failure(of: GameImport.openFile.rawValue, [0x2000, 0x1000, 7])
                == .host(.fatal("FSH_FOpenFile: bad mode")))

        try harness.write("games.log", at: 0x2000)
        #expect(try harness.call(.openFile, 0x2000, 0x1000, 1) == 0)
        let written = harness.machine.memory.readInt32(at: 0x1000)
        try harness.write("abc", at: 0x3000)
        try harness.call(.writeFile, 0x3000, 3, written)
        try harness.call(.closeFile, written)
        let saved = workspace.root.appending(path: "home/baseq3/games.log")
        #expect(try Data(contentsOf: saved) == Data("abc".utf8))
    }

    @Test("A list holds the names that fit with a zero after each, and `$modlist` lists mods with their titles")
    func listing() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        try harness.write("scripts", at: 0x2000)
        try harness.write(".txt", at: 0x2100)
        #expect(try harness.call(.listFiles, 0x2000, 0x2100, 0x3000, 100) == 2)
        let names = try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x3000), count: 16)
        #expect(Set(names.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }) == ["one.txt", "two.txt"])
        // id needs room for the name, its zero and one more byte.
        #expect(try harness.call(.listFiles, 0x2000, 0x2100, 0x3000, 9) == 0)
        #expect(try harness.call(.listFiles, 0x2000, 0x2100, 0x3000, 10) == 1)

        try harness.write("$modlist", at: 0x2000)
        #expect(try harness.call(.listFiles, 0x2000, 0x2100, 0x3000, 100) == 1)
        let mods = try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x3000), count: 13)
        #expect(mods == Array("mymod\u{0}My Mod\u{0}".utf8))
    }
}
