// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3TestSupport
import Quake3VM
import Testing
import TranslatedTestPrograms
import TranslatedVM

/// Tests of programs that were translated to Swift before the tests were built (T5.8 to T5.10).
///
/// `Scripts/translate-test-programs.sh` and `Scripts/translate-qvms.sh` make the translations. Without them these
/// tests are skipped.
@Suite("Translated modules", .tags(.parity))
struct TranslatedModuleTests {
    /// A translation by hand that gives every procedure to the interpreter.
    private enum InterpretedTranslation: TranslatedModule {
        /// A program whose first procedure calls one that returns without setting a value.
        static let contents: [UInt8] = {
            var assembler = QVMAssembler()
            assembler.add(3, 8)
            assembler.add(8, "second")
            assembler.add(5)
            assembler.add(4, 8)
            assembler.label("second")
            assembler.add(3, 8)
            assembler.add(6)
            assembler.add(4, 8)
            return assembler.contents
        }()

        /// The checksum of ``contents``.
        static let checksum = (try? QVMProgram(contents: contents, file: ""))?.checksum ?? ""

        /// Calls the second procedure in place of the first.
        ///
        /// - Parameters:
        ///   - procedure: The number of the procedure's first instruction.
        ///   - machine: The machine that runs the module.
        ///   - call: Where it is called from.
        ///   - site: The number of the calling instruction.
        /// - Returns: The second procedure's result.
        /// - Throws: A fault.
        static func call(
            _ procedure: Int32, in machine: inout VirtualMachine, _ call: TranslatedCall, site: Int32
        ) throws(VMError) -> Int32 {
            try machine.interpret(4, call)
        }
    }

    @Test("A procedure without a value returns its own number, however it is called, as id's interpreter has it")
    func leftoverValue() throws {
        let program = try QVMProgram(contents: InterpretedTranslation.contents, file: "")
        for translation in [InterpretedTranslation.self, nil] {
            var machine = VirtualMachine(
                program: program, name: "test", handler: ProgramHost(), translation: translation)
            #expect(try machine.call(0) == 4)
        }
    }

    @Test("A procedure runs as Swift only while its frame, its operands and the nesting have room")
    func room() throws {
        let program = try QVMProgram(contents: InterpretedTranslation.contents, file: "")
        let machine = VirtualMachine(program: program, name: "test", handler: ProgramHost())
        let top = Int32(program.memorySize)
        let bottom = top - 0x20000
        let call = TranslatedCall(programStack: top - 48, returnAddress: -1, operandDepth: 200, nesting: 0)
        let cases: [(frame: Int32, operands: Int32, hasRoom: Bool)] = [
            (bottom + 4, 55, true), (bottom, 55, false), (top - 48, 55, true), (top - 44, 55, false),
            (bottom + 4, 56, false),
        ]
        for (frame, operands, expected) in cases {
            let hasRoom = machine.hasRoom(frame: frame, operands: operands, call)
            #expect(hasRoom == expected, "frame \(frame), \(operands) operands")
        }
    }

    @Test("A jump out of the program is a fault of the instruction that jumps")
    func jumpOutside() throws {
        let program = try QVMProgram(contents: InterpretedTranslation.contents, file: "")
        var machine = VirtualMachine(program: program, name: "test", handler: ProgramHost())
        let call = TranslatedCall(programStack: 0x1000, returnAddress: -1, operandDepth: 0, nesting: 0)
        let count = Int32(program.instructionCount)
        for target in [-1, count] {
            #expect(throws: VMError(module: "test", programCounter: 2, reason: .invalidJump(target))) {
                try machine.jump(to: target, at: 2, frame: 0x1000, operands: [], call)
            }
        }
    }

    /// Returns the translation of a made-up program.
    ///
    /// - Parameter program: The program.
    /// - Returns: The translation, or `nil` when it wasn't made from this very file.
    private static func madeTranslation(of program: QVMProgram) -> (any TranslatedModule.Type)? {
        TranslatedTestPrograms.all.first { $0.checksum == program.checksum }
    }

    /// Returns the program of a fixture.
    ///
    /// - Parameter name: The fixture's name.
    /// - Returns: The program.
    /// - Throws: The file system's or the decoder's error.
    private static func program(_ name: String) throws -> QVMProgram {
        try QVMProgram(contents: try MadePrograms.contents(of: name), file: "vm/\(name).qvm")
    }

    @Test(
        "Every instruction, and 10,000 random sequences, give id's results and memory as Swift",
        .enabled(if: !TranslatedTestPrograms.all.isEmpty, "Scripts/translate-test-programs.sh wasn't run"))
    func matchesReference() throws {
        for name in ["operations", "sequences", "faults"] {
            #expect(Self.madeTranslation(of: try Self.program(name)) != nil, "\(name) changed since it was translated")
        }
        let trace = try ReferenceTrace(named: "virtual-machine.txt")
        var replay = MachineReplay(
            program: { try MadePrograms.contents(of: $0) }, translation: { Self.madeTranslation(of: $0) })
        let start = try #require(trace.steps.firstIndex { $0.verb == "vmload" && $0.field(0) == "operations" })
        var rowCount = 0
        for step in trace.steps[start...] where step.verb != "vminfo" {
            let rows = try replay.run(step)
            #expect(rows == step.rows.filter { $0.first != "print" }, "\(step)")
            rowCount += rows.count
        }
        #expect(rowCount > 10000)
    }

    @Test(
        "A fault in Swift is the interpreter's: the same reason, instruction and memory",
        .enabled(if: !TranslatedTestPrograms.all.isEmpty, "Scripts/translate-test-programs.sh wasn't run"),
        arguments: MadeFault.all.filter { $0.reason != .budgetExhausted })
    func faults(_ expected: MadeFault) throws {
        let program = try Self.program("faults")
        var errors: [VMError?] = []
        var checksums: [UInt32] = []
        for translation in [Self.madeTranslation(of: program), nil] {
            var machine = VirtualMachine(
                program: program, name: "faults", handler: ProgramHost(), translation: translation)
            let isTranslated = machine.isTranslated
            #expect(isTranslated == (translation != nil))
            do {
                _ = try machine.call(expected.index)
                errors.append(nil)
            } catch {
                errors.append(error)
            }
            checksums.append(machine.memory.checksum)
        }
        #expect(errors[0]?.reason == expected.reason)
        #expect(errors[0] == errors[1])
        #expect(checksums[0] == checksums[1])
    }

    @Test(
        "The retail modules make id's system calls and leave id's memory as Swift", .tags(.retailData),
        .enabled(if: RetailData.isAvailable && !TranslatedModules.all.isEmpty, "Scripts/translate-qvms.sh wasn't run"))
    func retailModulesMatchReference() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var translatedNames: [String] = []
        var replay = MachineReplay(
            program: { name in try #require(try files.contents(of: "vm/\(name).qvm")) },
            translation: { program in
                let translation = TranslatedModules.all.first { $0.checksum == program.checksum }
                if let translation { translatedNames.append("\(translation)") }
                return translation
            })
        for step in try ReferenceTrace(named: "retail-virtual-machine.txt").steps {
            #expect(try replay.run(step) == step.rows, "\(step)")
        }
        #expect(Set(translatedNames).count == 3)
    }

    @Test(
        "The translated user interface answers its version, and the same file with one byte changed is interpreted",
        .tags(.retailData),
        .enabled(if: RetailData.isAvailable && !TranslatedModules.all.isEmpty, "Scripts/translate-qvms.sh wasn't run"))
    func retailVersion() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var contents = try #require(try files.contents(of: VMModule.userInterface.path))
        for isChanged in [false, true] {
            // The last byte belongs to the literals, so the program still works.
            if isChanged { contents[contents.count - 1] ^= 1 }
            let program = try QVMProgram(contents: contents, file: "vm/ui.qvm")
            for translation in TranslatedModules.all {
                var machine = VirtualMachine(
                    program: program, name: "ui", handler: SilentHost(errorCall: 0), translation: translation)
                let isTranslated = machine.isTranslated
                #expect(isTranslated == (translation.checksum == program.checksum))
                #expect(try machine.call(0) == 4)
            }
            #expect(TranslatedModules.all.contains { $0.checksum == program.checksum } == !isChanged)
        }
    }
}
