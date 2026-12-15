// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Server

/// Tests of the server's frame and the operator's commands against id's server (7.6).
@Suite("Server commands", .tags(.parity))
struct ServerCommandTests {
    @Test(
        "The operator's commands, frames at each sv_fps, restarts and map changes behave as id's server",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailCommandsMatchReference() async throws {
        let labels = try await ServerClientTests.replayRetail("retail-commands.txt")
        // The player joins once, and again after three map changes and a restart that spawns the level again.
        #expect(labels["gamestate"] == 5)
    }

    @Test("Info strings print a pair a line, the key padded to 20 bytes, as Info_Print does")
    func informationPrintsAsId() {
        #expect(
            InfoString.printedPairs(of: "\\sv_hostname\\noname\\a\\b") == "sv_hostname         noname\na"
                + String(repeating: " ", count: 19) + "b\n")
        #expect(InfoString.printedPairs(of: "a_key_of_twenty_bytes\\x") == "a_key_of_twenty_bytesx\n")
        #expect(
            InfoString.printedPairs(of: "\\lonely") == "lonely" + String(repeating: " ", count: 14) + "MISSING VALUE\n")
        #expect(InfoString.printedPairs(of: "").isEmpty)
    }
}
