// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Collision
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Quake3VM

@testable import Quake3Server

/// A ``GameBridge`` with a machine whose every call is one of the game's system calls.
///
/// The machine's program passes its command, as the system call's number, and eight arguments on to the bridge,
/// and returns the bridge's answer. A test writes what a call reads into ``machine``'s memory, makes the call,
/// and reads what it wrote. The bridge has a room for its world, from the collision capture, and 64 entities at
/// ``entityStart``.
///
/// ```swift
/// var harness = try BridgeHarness(workspace: workspace)
/// #expect(try harness.call(.milliseconds) == 0)
/// ```
struct BridgeHarness: ~Copyable {
    /// The bridge.
    let bridge: GameBridge

    /// The machine that makes the calls.
    var machine: VirtualMachine

    /// The folder of the game's files, kept because it is deleted when the last reference goes.
    let workspace: TemporaryWorkspace

    /// Where the entities begin in the memory.
    static let entityStart: Int32 = 0x8000

    /// The distance between two entities, larger than the shared part as a real module's are.
    static let entityStride: Int32 = 600

    /// Where the players' states begin.
    static let playerStart: Int32 = 0x20000

    /// The distance between two players' states.
    static let playerStride: Int32 = 500

    /// Creates a bridge with eight client slots, a room for its world, and empty memory.
    ///
    /// - Parameters:
    ///   - workspace: The folder to make the game's files in.
    ///   - environment: The clocks the module reads.
    /// - Throws: The file system's or decoder's error.
    init(workspace: TemporaryWorkspace, environment: ServerEnvironment = .stopped) throws {
        var variables = ConsoleVariables()
        try ServerVariables.register(in: &variables)
        try variables.register("developer", defaultValue: "0", flags: .temporary)
        let files = try GameFileSystem(folders: try Self.makeGame(in: workspace))
        let bridge = GameBridge(variables: variables, files: files, environment: environment)
        bridge.clients = Array(repeating: ServerClient(), count: 8)
        let neighbour = #filePath.replacingOccurrences(of: "Quake3ServerTests", with: "Quake3CollisionTests")
        let trace = try ReferenceTrace(named: "collision.txt", besideTestFile: neighbour)
        bridge.world = ServerWorld(map: try CollisionMap(TestMaps.file("maps/room.bsp", in: trace)))
        bridge.state = .game

        var assembler = QVMAssembler()
        let frame: Int32 = 48
        assembler.add(3, .number(frame))
        for index in Int32(0)..<8 {
            assembler.add(9, .number(frame + 12 + 4 * index))
            assembler.add(29)
            assembler.add(33, .number(8 + 4 * index))
        }
        assembler.add(9, .number(frame + 8))
        assembler.add(29)
        assembler.add(49)
        assembler.add(5)
        assembler.add(4, .number(frame))
        let program = try QVMProgram(contents: assembler.contents, file: "vm/qagame.qvm")
        self.bridge = bridge
        self.workspace = workspace
        machine = VirtualMachine(program: program, name: "qagame", handler: bridge)
    }

    /// Makes a game of one archive, two loose files and a mod, for the file calls.
    ///
    /// - Parameter workspace: The folder to make it in.
    /// - Returns: The game's folders.
    /// - Throws: The file system's error.
    static func makeGame(in workspace: TemporaryWorkspace) throws -> GameFolders {
        _ = try workspace.makeBaseGame(inFolder: "data", archives: ["pak0.pk3"])
        _ = try workspace.write(Data("one".utf8), to: "data/baseq3/scripts/one.txt")
        _ = try workspace.write(Data("two".utf8), to: "data/baseq3/scripts/two.txt")
        var builder = ZipBuilder()
        builder.add("scripts/mod.txt", "mod\n")
        _ = try workspace.write(builder.data, to: "data/mymod/pak0.pk3")
        _ = try workspace.write(Data("My Mod".utf8), to: "data/mymod/description.txt")
        return GameFolders(data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
    }

    /// Makes a system call.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments, at most eight.
    /// - Returns: The bridge's answer.
    /// - Throws: `VMError` when the bridge ends the call.
    @discardableResult
    mutating func call(_ call: GameImport, _ arguments: Int32...) throws(VMError) -> Int32 {
        try machine.call(call.rawValue, arguments: arguments)
    }

    /// Makes a system call by number.
    ///
    /// - Parameters:
    ///   - number: The call's number.
    ///   - arguments: Its arguments, at most eight.
    /// - Returns: The bridge's answer.
    /// - Throws: `VMError` when the bridge ends the call.
    @discardableResult
    mutating func call(number: Int32, _ arguments: Int32...) throws(VMError) -> Int32 {
        try machine.call(number, arguments: arguments)
    }

    /// Makes a system call that the test expects to fail.
    ///
    /// - Parameters:
    ///   - number: The call's number.
    ///   - arguments: Its arguments, at most eight.
    /// - Returns: Why the bridge ended the call, or `nil` when it didn't.
    mutating func failure(of number: Int32, _ arguments: [Int32]) -> VMError.Reason? {
        do {
            _ = try machine.call(number, arguments: arguments)
            return nil
        } catch {
            return error.reason
        }
    }

    /// Writes text, with its zero byte.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - address: Where it goes.
    /// - Returns: `address`, for passing on.
    /// - Throws: `VMError.Reason` when it doesn't fit.
    @discardableResult
    mutating func write(_ text: String, at address: Int32) throws -> Int32 {
        try machine.memory.writeString(
            text, at: VMAddress(rawValue: address), capacity: text.gameBytes.count + 1)
        return address
    }

    /// Reads text up to its zero byte.
    ///
    /// - Parameter address: Where it begins.
    /// - Returns: The text.
    /// - Throws: `VMError.Reason` when it runs out of the memory.
    func text(at address: Int32) throws -> String {
        try machine.memory.string(at: VMAddress(rawValue: address))
    }

    /// Tells the bridge where the entities and players are, as a module does when it starts.
    ///
    /// - Throws: `VMError` when the bridge ends the call.
    mutating func locateGameData() throws {
        try call(
            .locateGameData, Self.entityStart, 64, Self.entityStride, Self.playerStart, Self.playerStride)
    }

    /// Returns the address of an entity.
    ///
    /// - Parameter number: The entity's number.
    /// - Returns: The address of its shared part.
    static func entity(_ number: Int32) -> Int32 { entityStart + entityStride * number }
}
