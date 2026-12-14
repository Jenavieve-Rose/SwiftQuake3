// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of loading modules and of calling them again from inside (chunk 5.5).
@Suite("Virtual machine loading")
struct MachineLoadingTests {
    /// A translation of another file, so it must never run.
    private enum OtherTranslation: TranslatedModule {
        /// The SHA-256 of nothing.
        static let checksum = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

        /// Records an issue.
        ///
        /// - Parameters:
        ///   - procedure: The number of the procedure's first instruction.
        ///   - machine: The machine that runs the module.
        ///   - call: Where it is called from.
        ///   - site: The number of the calling instruction.
        /// - Returns: Zero.
        /// - Throws: Nothing.
        static func call(
            _ procedure: Int32, in machine: inout VirtualMachine, _ call: TranslatedCall, site: Int32
        ) throws(VMError) -> Int32 {
            Issue.record("a translation ran for a file it was not made from")
            return 0
        }
    }

    /// Returns game files with a program for the user interface.
    ///
    /// - Parameters:
    ///   - contents: The program's bytes, or `nil` for no such file.
    ///   - workspace: The folder to make them in.
    /// - Returns: The files.
    /// - Throws: The file system's error.
    private static func files(_ contents: [UInt8]?, in workspace: TemporaryWorkspace) throws -> GameFileSystem {
        let folders = GameFolders(
            data: try workspace.makeDirectory("data"), saved: try workspace.makeDirectory("saved"))
        _ = try workspace.write(Data("// nothing\n".utf8), to: "data/baseq3/default.cfg")
        if let contents { _ = try workspace.write(Data(contents), to: "data/baseq3/vm/ui.qvm") }
        return try GameFileSystem(folders: folders)
    }

    @Test("Loading prints what id prints, and a missing or bad file does what id does")
    func messages() throws {
        let trace = try ReferenceTrace(named: "virtual-machine.txt")
        let names = ["missing", "magic", "code"]
        let steps = trace.steps.filter { $0.verb == "vmload" && names.contains($0.field(0)) }
        #expect(steps.count == 3)
        for step in steps {
            let file = trace.steps.first { $0.verb == "loose" && $0.field(0).hasSuffix("/\(step.field(0)).qvm") }
            let workspace = try TemporaryWorkspace()
            let files = try Self.files(file.map { Array($0.field(1).gameBytes.dropFirst()) }, in: workspace)
            var printed = ""
            var rows: [[String]] = []
            do {
                let machine = try VirtualMachine.load(
                    .userInterface, from: files, handler: ProgramHost(), print: { printed += $0 })
                let isMissing = machine == nil
                #expect(isMissing)
                rows = [["print", printed]]
            } catch {
                rows = [["print", printed], ["fatal", error.message]]
            }
            let expected = step.rows.map { row in row.map { $0.replacing(step.field(0), with: "ui") } }
            #expect(rows == expected, "\(step)")
        }
    }

    @Test("Any other fault of a file says where it is")
    func badInstruction() throws {
        var assembler = QVMAssembler()
        assembler.add(99)
        let workspace = try TemporaryWorkspace()
        let files = try Self.files(assembler.contents, in: workspace)
        #expect(throws: EngineError.fatal("vm/ui.qvm, code, offset 33: unknown instruction 99")) {
            _ = try VirtualMachine.load(.userInterface, from: files, handler: ProgramHost(), print: { _ in }) == nil
        }
    }

    @Test("A translation of another file is never run, and the console says so")
    func otherTranslation() throws {
        let workspace = try TemporaryWorkspace()
        let files = try Self.files(try MadePrograms.contents(of: "operations"), in: workspace)
        let translations: [any TranslatedModule.Type] = [OtherTranslation.self]
        for (execution, message) in [
            (VMExecution.translated, "vm/ui.qvm is not the file that was translated, so it is interpreted.\n"),
            (.native, "vm/ui.qvm is not the file that was translated, so it is interpreted.\n"), (.interpreted, ""),
        ] {
            var printed = ""
            let loaded = try VirtualMachine.load(
                .userInterface, from: files, handler: ProgramHost(), execution: execution, translations: translations,
                print: { printed += $0 })
            guard var machine = loaded else {
                Issue.record("the file was not found")
                return
            }
            #expect(printed == "Loading vm file vm/ui.qvm.\n" + message)
            let isTranslated = machine.isTranslated
            #expect(!isTranslated)
            #expect(try machine.call(0, arguments: [3, 0]) == 2)
        }
        // Nor when it is given directly.
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "operations"), file: "")
        var machine = VirtualMachine(
            program: program, name: "ui", handler: ProgramHost(), translation: OtherTranslation.self)
        #expect(try machine.call(0, arguments: [3, 0]) == 2)
    }

    @Test("A restart gives the memory that the program began with")
    func restart() throws {
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "operations"), file: "")
        var machine = VirtualMachine(program: program, name: "ui", handler: ProgramHost())
        let before = machine.memory.checksum
        _ = try machine.call(0, arguments: [3, 0])
        let after = machine.memory.checksum
        #expect(after != before)
        machine.restart()
        let restarted = machine.memory.checksum
        #expect(restarted == before)
    }

    @Test("A fault inside a nested call ends both, and leaves the machine ready")
    func nestedFault() throws {
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "faults"), file: "")
        var isNested = false
        let host = ClosureHost { _, _, machine throws(VMError.Reason) in
            isNested = true
            do throws(VMError) {
                return try machine.call(5)
            } catch {
                throw error.reason
            }
        }
        var machine = VirtualMachine(program: program, name: "faults", handler: host)
        for _ in 0..<2 {
            var reason: VMError.Reason?
            do throws(VMError) {
                _ = try machine.call(4)
            } catch {
                reason = error.reason
            }
            #expect(reason == .divisionByZero)
        }
        #expect(isNested)
    }

    @Test("A module and its host that call each other without end fail, long before the thread's stack is full")
    func endlessNestedCalls() throws {
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "faults"), file: "")
        var callCount = 0
        let host = ClosureHost { _, _, machine throws(VMError.Reason) in
            callCount += 1
            do throws(VMError) {
                return try machine.call(4)
            } catch {
                throw error.reason
            }
        }
        var machine = VirtualMachine(program: program, name: "faults", handler: host)
        for _ in 0..<2 {
            callCount = 0
            var reason: VMError.Reason?
            do throws(VMError) {
                _ = try machine.call(4)
            } catch {
                reason = error.reason
            }
            #expect(reason == .nestedTooDeep)
            #expect(callCount == VirtualMachine.callLimit)
        }
    }

    @Test("The user interface answers its version", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailVersion() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        guard
            var machine = try VirtualMachine.load(
                .userInterface, from: files, handler: SilentHost(errorCall: 0), print: { _ in })
        else {
            Issue.record("vm/ui.qvm was not found")
            return
        }
        #expect(try machine.call(0) == 4)
    }
}
