// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module treats players as the retail bytecode does (T7.9, design doc D-5).
@Suite("Native game module players")
struct NativePlayerTests {
    @Test(
        "A player connects, moves, chats, votes, spectates and uses cheats in the room as with the bytecode",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func playerMatchesBytecode() async throws {
        try await PlayerComparison.compare(playerCount: 1)
    }

    @Test(
        "Two players chat, follow each other and vote in the room as with the bytecode",
        .disabled("Needs Phase 15: a second human player connects from the network, with a challenge (15.2)"),
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func playersMatchBytecode() async throws {
        try await PlayerComparison.compare(playerCount: 2)
    }
}
