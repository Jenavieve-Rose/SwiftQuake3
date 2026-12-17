// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests of the game's system calls for the server: configstrings, clients, settings and the map's text (7.3).
@Suite("Game bridge, server calls")
struct GameBridgeServerTests {
    @Test("A configstring changes, is read back cut to the buffer, and goes to clients that have the game state")
    func configurationStrings() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.clients[2].connection = .primed
        try harness.call(.setConfigurationString, 5, try harness.write("hello", at: 0x1000))
        try harness.call(.setConfigurationString, 5, 0x1000)
        #expect(harness.bridge.configurationStrings[5] == "hello")
        #expect(harness.bridge.clients[2].reliableSequence == 1)
        #expect(harness.bridge.clients[2][command: 1] == "cs 5 \"hello\"\n")
        #expect(harness.bridge.clients[1].reliableSequence == 0)
        try harness.call(.configurationString, 5, 0x2000, 3)
        #expect(try harness.text(at: 0x2000) == "he")
        try harness.call(.setConfigurationString, 5, 0)
        #expect(harness.bridge.configurationStrings[5] == "")

        #expect(
            harness.failure(of: GameImport.setConfigurationString.rawValue, [1024, 0x1000])
                == .host(.drop("SV_SetConfigstring: bad index 1024\n")))
        #expect(
            harness.failure(of: GameImport.configurationString.rawValue, [5, 0x2000, 0])
                == .host(.drop("SV_GetConfigstring: bufferSize == 0")))
        #expect(
            harness.failure(of: GameImport.configurationString.rawValue, [-1, 0x2000, 8])
                == .host(.drop("SV_GetConfigstring: bad index -1\n")))
    }

    @Test("A client's settings set its name, and are read back; numbers outside the slots are refused")
    func userInfo() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        try harness.call(.setUserInfo, 3, try harness.write("\\name\\Visor\\rate\\25000", at: 0x1000))
        #expect(harness.bridge.clients[3].name == "Visor")
        try harness.call(.userInfo, 3, 0x2000, 64)
        #expect(try harness.text(at: 0x2000) == "\\name\\Visor\\rate\\25000")
        #expect(
            harness.failure(of: GameImport.setUserInfo.rawValue, [8, 0x1000])
                == .host(.drop("SV_SetUserinfo: bad index 8\n")))
        #expect(
            harness.failure(of: GameImport.userInfo.rawValue, [8, 0x2000, 64])
                == .host(.drop("SV_GetUserinfo: bad index 8\n")))

        try harness.call(.serverInfo, 0x2000, 1024)
        let expected = harness.bridge.variables.infoString(of: .serverInfo, size: .standard).text
        #expect(try harness.text(at: 0x2000) == expected)
        #expect(expected.contains("\\sv_hostname\\noname"))
    }

    @Test("Commands go to the clients named or to all that have the game state; other numbers are passed over")
    func clientMessages() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.clients[1].connection = .primed
        harness.bridge.clients[3].connection = .connected
        try harness.write("print \"hi\"\n", at: 0x1000)
        try harness.call(.serverCommand, -1, 0x1000)
        try harness.call(.serverCommand, 3, 0x1000)
        try harness.call(.serverCommand, 8, 0x1000)
        #expect(harness.bridge.clients.map(\.reliableSequence) == [0, 1, 0, 1, 0, 0, 0, 0])
        #expect(harness.bridge.clients[1][command: 1] == "print \"hi\"\n")
        #expect(harness.bridge.clients[3][command: 1] == "print \"hi\"\n")

        // A zombie is already dropped, and a number outside the slots names no one: neither tells anyone.
        harness.bridge.clients[2].connection = .zombie
        try harness.call(.dropClient, 2, try harness.write("was kicked", at: 0x2000))
        try harness.call(.dropClient, 9, 0x2000)
        #expect(harness.bridge.clients.map(\.reliableSequence) == [0, 1, 0, 1, 0, 0, 0, 0])
    }

    @Test("Bots get the first free slot and give it back; a client's last command is copied as `usercmd_t`")
    func botsAndCommands() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.clients[0].connection = .connected
        #expect(try harness.call(.allocateBotClient) == 1)
        #expect(harness.bridge.clients[1].connection == .active)
        try harness.call(.freeBotClient, 1)
        #expect(harness.bridge.clients[1].connection == .free)
        #expect(
            harness.failure(of: GameImport.freeBotClient.rawValue, [99])
                == .host(.drop("SV_BotFreeClient: bad clientNum: 99")))
        for client in harness.bridge.clients.indices { harness.bridge.clients[client].connection = .active }
        #expect(try harness.call(.allocateBotClient) == -1)

        var command = UserCommand()
        command.serverTime = 1000
        command.angles = SIMD3(1, -2, 3)
        command.buttons = 5
        command.weapon = 7
        command.forward = 127
        command.right = -128
        command.up = 1
        harness.bridge.clients[4].lastCommand = command
        try harness.call(.userCommand, 4, 0x1000)
        let bytes = try harness.machine.memory.readBytes(at: VMAddress(rawValue: 0x1000), count: 24)
        #expect(bytes.prefix(4) == [0xE8, 0x03, 0, 0])
        #expect(bytes[8..<12] == [0xFE, 0xFF, 0xFF, 0xFF])
        #expect(bytes[20..<24] == [7, 127, 0x80, 1])
        #expect(
            harness.failure(of: GameImport.userCommand.rawValue, [8, 0x1000])
                == .host(.drop("SV_GetUsercmd: bad clientNum:8")))
    }

    @Test("The map's text comes a word at a time, and the end answers false once")
    func entityText() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        harness.bridge.entityText = ScriptTokenizer("{\n\"classname\" \"worldspawn\"\n}\n")
        var words: [String] = []
        while try harness.call(.entityToken, 0x1000, 64) != 0 { words.append(try harness.text(at: 0x1000)) }
        #expect(words == ["{", "classname", "worldspawn", "}"])
        #expect(try harness.text(at: 0x1000) == "")
    }

    @Test("Debug polygons do nothing, bots are off until a level latches them on, and unknown numbers end the call")
    func otherCalls() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        #expect(try harness.call(.createDebugPolygon, 1, 3, 0x1000) == 0)
        try harness.call(.deleteDebugPolygon, 1)
        #expect(try harness.call(number: 200) == 0)
        #expect(harness.failure(of: 46, []) == .host(.drop("Bad game system trap: 46")))
        #expect(harness.failure(of: 212, []) == .host(.drop("Bad game system trap: 212")))
        #expect(GameImport.allCases.map(\.rawValue) == Array(0...45))
    }
}
