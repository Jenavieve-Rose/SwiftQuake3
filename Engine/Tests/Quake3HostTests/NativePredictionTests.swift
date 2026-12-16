// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Host
import Quake3TestSupport
import Testing

/// Ledger L-4 (T8.7, 8.8b): the native cgame predicts a playing player exactly as the bytecode does.
///
/// A demo never predicts (`CG_PredictPlayerState` only interpolates during playback), so Phase 8 could compare the
/// two cgames only on demos. Here the scripted session of T13.4 runs twice on `q3dm1` through a local server, once
/// with the bytecode cgame (`vm_cgame 1`) and once with the native one (`vm_cgame 0`). The session moves, picks up
/// weapons, fires, takes damage, dies and respawns, so prediction, its errors and its events all run; the
/// renderer's and the sound system's calls must be the same, call for call.
///
/// The server isn't pure (`sv_pure 0`): on a pure server the client runs the bytecode whatever `vm_cgame` says, as
/// id's `VM_Create` refused native code there.
@Suite(
    "L-4: the native cgame's prediction", .tags(.retailData, .parity),
    .enabled(if: RetailData.isAvailable, "Needs the retail data"))
@ClientActor
struct NativePredictionTests {
    @Test("The native cgame predicts a playing player to the bytecode's render and sound calls (T8.7, 8.8b)")
    func nativePredictionMatchesBytecode() async throws {
        let bytecode = try await Self.calls(cgame: 1)
        let native = try await Self.calls(cgame: 0)
        #expect(bytecode.count > 10_000)
        #expect(native.count == bytecode.count)
        let first = zip(native, bytecode).enumerated().first { $0.element.0 != $0.element.1 }
        let index = first?.offset ?? 0
        let before = bytecode[max(0, index - 12)..<index].joined(separator: "\n")
        #expect(
            first == nil,
            "call \(index): \(first?.element.0 ?? "") ≠ \(first?.element.1 ?? ""), after:\n\(before)")
    }

    /// Returns every render and sound call the scripted session makes with one cgame.
    ///
    /// - Parameter cgame: The value of `vm_cgame`: 0 for the native cgame, 1 for the interpreted bytecode.
    /// - Returns: The calls, in order.
    /// - Throws: An error when the session doesn't start or a step of the script fails.
    static func calls(cgame: Int) async throws -> [String] {
        let session = try await HostSession.start(
            commandLine: "+set sv_pure 0 +set vm_cgame \(cgame) " + ScriptedSessionTests.commandLine)
        _ = try await ScriptedSessionTests.play(session)
        // Only the bytecode cgame is loaded from a file; the native one is built in.
        let loadedFromFile = session.host.takeOutput().contains("Loading vm file vm/cgame.qvm.")
        #expect(loadedFromFile == (cgame != 0), "vm_cgame \(cgame)")
        return session.recording.takeLines()
    }
}
