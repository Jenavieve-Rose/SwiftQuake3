// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Testing

@testable import Quake3Server

/// Tests the parts of a server's state that need neither a map nor a game module.
@Suite("Server state")
struct ServerStateTests {
    @Test("Only a text that changed needs an update, and a number has to be one of the 1,024")
    func changes() throws {
        var strings = ConfigurationStrings()
        let results = [
            try strings.set("a", at: 1023), try strings.set("a", at: 1023), try strings.set("", at: 1023),
            try strings.set("", at: 5),
        ]
        #expect(results == [true, false, true, false])
        for index in [-1, 1024] {
            #expect(throws: EngineError.drop("SV_SetConfigstring: bad index \(index)")) {
                _ = try strings.set("a", at: index)
            }
            #expect(strings[index].isEmpty)
        }
    }

    @Test("A long text goes out in parts that join to the whole", arguments: [0, 999, 1000, 1998, 1999, 2998, 8191])
    func parts(size: Int) {
        let text = String(gameBytes: (0..<size).map { UInt8(97 + $0 % 26) })
        let commands = ConfigurationStrings.updateCommands(for: text, at: 1).map { CommandArguments(tokenizing: $0) }
        #expect(commands.map { $0[2] }.joined() == text)
        #expect(commands.allSatisfy { $0[1] == "1" && $0[2].gameBytes.count <= 999 })
        let middle = [String](repeating: "bcs1", count: max(commands.count - 2, 0))
        #expect(commands.map { $0[0] } == (size < 1000 ? ["cs"] : ["bcs0"] + middle + ["bcs2"]))
    }

    @Test("The variables start with id's values")
    func variables() throws {
        var variables = ConsoleVariables()
        try ServerVariables.register(in: &variables)
        #expect(variables.integer("sv_fps") == 20)
        #expect(variables.integer("protocol") == 68)
        #expect(variables["mapname"]?.flags == [.serverInfo, .readOnly])
        #expect(variables.all.count == 40)
    }

    @Test(
        "The number of clients stays between those in use and 64",
        arguments: [("0", 1, 1), ("99", 1, 64), ("4", 6, 6)])
    func clientCount(wanted: String, minimum: Int, expected: Int) throws {
        var variables = ConsoleVariables()
        try ServerVariables.register(in: &variables)
        try variables.set("sv_maxclients", to: wanted, by: .player)
        #expect(variables.integer("sv_maxclients") == 8)
        let count = try ServerVariables.boundClientCount(minimum: minimum, in: &variables)
        #expect(count == expected)
    }
}
