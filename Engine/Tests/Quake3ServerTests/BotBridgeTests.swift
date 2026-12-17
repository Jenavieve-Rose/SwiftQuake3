// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Quake3VM

import Testing

@testable import Quake3Server

/// Tests of the bot-library calls the server answers before the library's later parts arrive (`sv_game.c`,
/// `sv_bot.c`), made through the module's memory as a game module makes them.
struct BotBridgeTests {
    /// Returns the little-endian 32-bit word at an address of the harness's memory.
    ///
    /// - Parameters:
    ///   - address: The word's address.
    ///   - harness: The harness whose memory to read.
    /// - Returns: The word.
    /// - Throws: `VMError.Reason` when the address is outside the memory.
    private func word(at address: Int32, in harness: borrowing BridgeHarness) throws -> UInt32 {
        let bytes = try harness.machine.memory.readBytes(at: VMAddress(rawValue: address), count: 4)
        return bytes.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    @Test("Library variables are set and read back cut to the module's buffer")
    func libraryVariables() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        try harness.write("maxclients", at: 0x1000)
        try harness.write("64", at: 0x1100)
        #expect(try harness.call(number: 202, 0x1000, 0x1100) == 0)
        try harness.write("xxxx", at: 0x1200)
        #expect(try harness.call(number: 203, 0x1000, 0x1200, 2) == 0)
        #expect(try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x1200), count: 3) == [54, 0, 120])
        #expect(try harness.call(number: 304) == 0)
    }

    @Test("Elementary actions reach the bot's input, which BOTLIB_EA_GET_INPUT writes as bot_input_t")
    func actionsThroughMemory() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.bots.library.actions = ElementaryActions(clientCount: 8)
        try harness.call(number: 406, 2)
        try harness.call(number: 417, 2)
        try harness.machine.memory.writeVector(Vector3(0, 1, 0), at: VMAddress(rawValue: 0x1000))
        try harness.call(number: 419, 2, 0x1000, Int32(bitPattern: Float(500).bitPattern))
        try harness.machine.memory.writeVector(Vector3(5, 90, 0), at: VMAddress(rawValue: 0x1100))
        try harness.call(number: 420, 2, 0x1100)
        try harness.call(number: 416, 2, 7)
        try harness.call(number: 422, 2, Int32(bitPattern: Float(0.25).bitPattern), 0x2000)
        typealias Layout = BotMemoryLayout.Input
        let base = Int32(0x2000)
        #expect(try word(at: base + Int32(Layout.thinkTime), in: harness) == Float(0.25).bitPattern)
        #expect(try word(at: base + Int32(Layout.direction) + 4, in: harness) == Float(1).bitPattern)
        #expect(try word(at: base + Int32(Layout.speed), in: harness) == Float(400).bitPattern)
        #expect(try word(at: base + Int32(Layout.viewAngles) + 4, in: harness) == Float(90).bitPattern)
        #expect(try word(at: base + Int32(Layout.actions), in: harness) == 0x11)
        #expect(try word(at: base + Int32(Layout.weapon), in: harness) == 7)
        try harness.call(number: 423, 2)
        #expect(harness.bridge.bots.library.actions.inputs[2].actions == .jumpedLastFrame)
    }

    @Test("A bot's move is decoded from usercmd_t and becomes the client's last command")
    func userCommand() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        let bytes: [UInt8] = [0x10, 0x27, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 0x41, 0, 0, 0, 5, 0x7F, 0x81, 0]
        try harness.machine.memory.writeBytes(bytes, at: VMAddress(rawValue: 0x1000))
        try harness.call(number: 211, 3, 0x1000)
        let command = harness.bridge.clients[3].lastCommand
        #expect(command.serverTime == 10_000 && command.angles == SIMD3(1, 2, 3) && command.buttons == 0x41)
        #expect(command.weapon == 5 && command.forward == 127 && command.right == -127 && command.up == 0)
        try harness.call(number: 211, 99, 0x1000)
    }

    @Test("A bot reads its reliable commands as console messages, cut to its buffer")
    func consoleMessages() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        #expect(try harness.call(number: 210, 1, 0x1000, 64) == 0)
        harness.bridge.clients[1].reliableSequence = 2
        harness.bridge.clients[1][command: 1] = "print \"hello\"\n"
        #expect(try harness.call(number: 210, 1, 0x1000, 6) == 1)
        #expect(try harness.text(at: 0x1000) == "print")
        #expect(try harness.call(number: 210, 1, 0x1000, 64) == 0)
        #expect(harness.bridge.clients[1].reliableAcknowledge == 2)
        #expect(try harness.call(number: 210, 99, 0x1000, 64) == 0)
    }

    @Test("A bot's snapshot entities are those of its latest frame")
    func snapshotEntities() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        let sequence = Int(harness.bridge.clients[1].channel.channel.outgoingSequence) & (ClientFrame.count - 1)
        harness.bridge.clients[1].frames[sequence].entities = [EntityState(number: 17), EntityState(number: 40)]
        #expect(try harness.call(number: 209, 1, 1) == 40)
        #expect(try harness.call(number: 209, 1, 2) == -1)
        #expect(try harness.call(number: 209, 99, 0) == -1)
    }
}
