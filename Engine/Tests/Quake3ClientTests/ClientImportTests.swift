// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Client

/// Sends every import number of the cgame and the user interface through its bridge (T8.4).
///
/// The bridges' switches have no default, so the compiler already refuses an import without an answer. These tests
/// prove the other half: that the numbers are id's (`cg_public.h`, `ui_public.h`), that each one reaches an answer
/// rather than the bad-trap error, and that the numbers id refuses are refused with id's message.
@Suite("Client imports")
struct ClientImportTests {
    @Test("The cgame's imports are numbered as id's and each has an answer (T8.4)")
    func everyClientGameImportIsAnswered() throws {
        #expect(ClientGameImport.allCases.map(\.rawValue) == Array(0...89))
        var harness = try ImportHarness(handler: { $0.clientGameBridge })
        for call in ClientGameImport.allCases where call != .loadModel {
            let isRefused = harness.isRefused(call.rawValue)
            #expect(!isRefused, "\(call)")
        }
        let loadModel = harness.refusal(of: ClientGameImport.loadModel.rawValue)
        #expect(loadModel == "Bad cgame system trap: 21")
        let pastLast = harness.refusal(of: 90)
        #expect(pastLast == "Bad cgame system trap: 90")
        let farPast = harness.refusal(of: 200)
        #expect(farPast == "Bad cgame system trap: 200")
    }

    @Test("The user interface's imports are numbered as id's and each has an answer (T8.4)")
    func everyUserInterfaceImportIsAnswered() throws {
        #expect(UserInterfaceImport.allCases.map(\.rawValue) == Array(0...87))
        var harness = try ImportHarness(handler: { $0.userInterfaceBridge })
        for call in UserInterfaceImport.allCases where call != .loadModel {
            let isRefused = harness.isRefused(call.rawValue)
            #expect(!isRefused, "\(call)")
        }
        let loadModel = harness.refusal(of: UserInterfaceImport.loadModel.rawValue)
        #expect(loadModel == "Bad UI system trap: 30")
        let pastLast = harness.refusal(of: 88)
        #expect(pastLast == "Bad UI system trap: 88")
    }

    @Test("A CD key is checked as id checks it")
    func cdKeysAreCheckedAsIdChecksThem() {
        #expect(!GameClient.isValidCDKey(String(repeating: " ", count: 16), checksum: nil))
        #expect(!GameClient.isValidCDKey("237ABCDGHJLPRSTW2", checksum: nil))
        #expect(GameClient.isValidCDKey("237abcdghjlprstw", checksum: nil))
        // The sum of "237ABCDGHJLPRSTW" is 1,131, whose low byte is 0x6b.
        #expect(GameClient.isValidCDKey("237ABCDGHJLPRSTW", checksum: "6B"))
        #expect(!GameClient.isValidCDKey("237ABCDGHJLPRSTW", checksum: "6c"))
        #expect(!GameClient.isValidCDKey("237ABCDGHJLPRSTW", checksum: "06b"))
    }
}

/// A client with no game data and one small program, which passes its first argument to a bridge as a system call
/// number and the rest as that call's arguments.
///
/// ```swift
/// var harness = try ImportHarness(handler: { $0.clientGameBridge })
/// #expect(harness.refusal(of: 90) == "Bad cgame system trap: 90")
/// ```
struct ImportHarness: ~Copyable {
    /// The client whose bridges answer.
    let client: GameClient

    /// The program, whose memory the calls read and write.
    var machine: VirtualMachine

    /// The folders of the empty game, kept until the harness ends.
    let workspace: TemporaryWorkspace

    /// Creates a client and a program whose calls go to one of the client's bridges.
    ///
    /// - Parameter handler: Picks the bridge from the client.
    /// - Throws: An error when the game's folders can't be made.
    init(handler: (GameClient) -> any SystemCallHandler) throws {
        let workspace = try TemporaryWorkspace()
        _ = try workspace.makeBaseGame(inFolder: "data", archives: ["pak0.pk3"])
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let recording = CallRecording()
        let variables = ConsoleVariables()
        let client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: recording),
            sound: RecordingSoundSystem(files: files, recording: recording), variables: variables)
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
        let program = try QVMProgram(contents: assembler.contents, file: "vm/cgame.qvm")
        self.workspace = workspace
        self.client = client
        machine = VirtualMachine(program: program, name: "cgame", handler: handler(client))
    }

    /// Returns `true` if the bridge refused a call number as one it doesn't know; otherwise, `false`.
    ///
    /// Any other answer, an error included, means the call has a handler: with zeros for arguments many calls stop
    /// the level for a reason of their own.
    ///
    /// - Parameter number: The call's number.
    /// - Returns: Whether the call was refused.
    mutating func isRefused(_ number: Int32) -> Bool {
        refusal(of: number)?.contains("system trap") == true
    }

    /// Returns the message of the error a call ended with, or `nil` when it returned.
    ///
    /// - Parameter number: The call's number.
    /// - Returns: The message of the host's error, a description of another error, or `nil`.
    mutating func refusal(of number: Int32) -> String? {
        do {
            _ = try machine.call(number, arguments: [0, 0, 0, 0, 0, 0, 0])
            return nil
        } catch {
            guard case .host(let failure) = error.reason else { return "\(error.reason)" }
            return failure.message
        }
    }
}
