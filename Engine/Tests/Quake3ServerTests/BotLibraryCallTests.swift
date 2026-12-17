// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// T14.7's call half: the server knows every bot-library system call by id's number, reads exactly the argument
/// words id's `SV_GameSystemCalls` reads for it, and has a handler for each.
///
/// Every handler is a `switch` over its group's enum with no `default`, so a call without a handler doesn't
/// build; these tests check the numbering and the words against id, and run every call.
/// `Fixtures/bot-library-calls.tsv` comes from `Reference/botcalls.py`, which reads id's `g_public.h` and
/// `sv_game.c`.
struct BotLibraryCallTests {
    /// The calls of the fixture: id's number, name and argument words for each.
    ///
    /// - Returns: The calls in id's order.
    /// - Throws: The file system's error, or a test failure when a line is malformed.
    private func idCalls() throws -> [(number: Int32, name: String, words: String)] {
        try ReferenceTrace.lines(ofFixture: "bot-library-calls.tsv").filter { !$0.hasPrefix("#") }.map { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            try #require(fields.count == 3)
            return (try #require(Int32(fields[0])), fields[1], fields[2])
        }
    }

    @Test("Every call has id's number and reads id's argument words (T14.7)")
    func numbersAndWords() throws {
        let calls = try idCalls()
        #expect(calls.count == 137)
        #expect(BotLibraryCall.allCases.count == calls.count)
        #expect(BotLibraryCall.allCases.map(\.number).sorted() == calls.map(\.number))
        for call in calls {
            let port = try #require(BotLibraryCall(number: call.number), "\(call.name)")
            #expect(port.number == call.number)
            #expect(port.signature == call.words, "\(call.name)")
        }
        #expect(BotLibraryCall(number: 199) == nil && BotLibraryCall(number: 582) == nil)
        #expect(BotLibraryCall(number: 212) == nil && BotLibraryCall(number: 299) == nil)
        #expect(GameImport.allCases.allSatisfy { BotLibraryCall(number: $0.rawValue) == nil })
    }

    /// Returns argument words that are valid for a call: a scratch block for each address, 1.0 for each float,
    /// and 1 for each integer.
    ///
    /// - Parameter call: The call.
    /// - Returns: The words, in order.
    private func validWords(for call: BotLibraryCall) -> [Int32] {
        call.signature.utf8.enumerated().map { index, kind in
            switch kind {
            case UInt8(ascii: "a"): 0x1000 + 0x400 * Int32(index)
            case UInt8(ascii: "f"): Int32(bitPattern: Float(1).bitPattern)
            default: 1
            }
        }
    }

    /// The arguments, by call number and word number, where id's library accepts a null pointer.
    ///
    /// The game passes no state for an entity out of use, may pass no long-term goal to `BotChooseNBGItem`, no
    /// points to `AAS_TraceAreas` and no point to `AAS_PointReachabilityAreaIndex`; the movement AI's calls
    /// answer a null goal as id's do.
    private static let nullableArguments: Set<[Int32]> = [
        [BotLibraryCall.core(.updateEntity).number, 2], [BotLibraryCall.intelligence(.chooseNearbyGoal).number, 5],
        [BotLibraryCall.intelligence(.moveToGoal).number, 3],
        [BotLibraryCall.intelligence(.movementViewTarget).number, 2],
        [BotLibraryCall.intelligence(.predictVisiblePosition).number, 3],
        [BotLibraryCall.navigation(.traceAreas).number, 4],
        [BotLibraryCall.navigation(.pointReachabilityAreaIndex).number, 1],
    ]

    @Test("Every call reaches its handler, which reads only its own words and every address it is given (T14.7)")
    func everyCallRuns() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        var handled: [Int32] = []
        var answerable: [Int32] = []
        for call in BotLibraryCall.allCases {
            let words = validWords(for: call)
            guard words.count <= 8 else {
                // The harness passes eight words; past them a call reads zeros, which may not be valid for it.
                let failure = harness.failure(of: call.number, Array(repeating: 0, count: 8))
                #expect(failure.map(Self.isUnported) != true, "call \(call.number)")
                continue
            }
            answerable.append(call.number)
            guard let failure = harness.failure(of: call.number, words) else {
                handled.append(call.number)
                // id's release library ignores the test call's arguments, so a null address does no harm there.
                guard call != .core(.test) else { continue }
                for (index, kind) in call.signature.utf8.enumerated() where kind == UInt8(ascii: "a") {
                    guard !Self.nullableArguments.contains([call.number, Int32(index + 1)]) else { continue }
                    var nulled = words
                    nulled[index] = 0
                    #expect(
                        harness.failure(of: call.number, nulled) == .invalidAddress(0),
                        "call \(call.number) argument \(index + 1)")
                }
                continue
            }
            Issue.record("call \(call.number): \(failure)")
        }
        #expect(handled == answerable)
    }

    /// Returns `true` if a call ended with the drop of a part that a later chunk ports; otherwise, `false`.
    ///
    /// No call does now; the check stays so a part taken out again fails the test.
    ///
    /// - Parameter reason: Why the call ended.
    /// - Returns: Whether the reason is such a drop.
    private static func isUnported(_ reason: VMError.Reason) -> Bool {
        guard case .host(.drop(let text)) = reason else { return false }
        return text.contains(" comes with 14.") || text.contains(" comes later in 14.")
    }
}
