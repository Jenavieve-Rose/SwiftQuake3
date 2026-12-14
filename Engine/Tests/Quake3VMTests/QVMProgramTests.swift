// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of decoding `.qvm` files (T5.1 and T5.6).
@Suite("QVM programs")
struct QVMProgramTests {
    /// Returns the error that decoding a file gives.
    ///
    /// - Parameter contents: The file's bytes.
    /// - Returns: The error, or `nil` when the file is a valid program.
    private static func error(decoding contents: [UInt8]) -> MalformedDataError? {
        do {
            _ = try QVMProgram(contents: contents, file: "vm/test.qvm")
            return nil
        } catch {
            return error
        }
    }

    @Test("All 60 instructions decode, with the operands they have")
    func everyInstruction() throws {
        var assembler = QVMAssembler()
        for opcode in Opcode.allCases {
            assembler.add(opcode.rawValue, opcode.operandSize == 0 ? nil : 4)
        }
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        #expect(Opcode.allCases.count == 60)
        #expect(program.instructionCount == 60)
        for opcode in Opcode.allCases {
            let expected = QVMInstruction(opcode: opcode, operand: opcode.operandSize == 0 ? 0 : 4)
            #expect(program[Int(opcode.rawValue)] == expected)
        }
        #expect(program[3].description == "ENTER 4")
        #expect(program[5].description == "CALL")
        #expect(program.instructionIndex(atCodeOffset: 3) == 3)
        #expect(program.instructionIndex(atCodeOffset: 4) == nil)
        #expect(program.instructionIndex(atCodeOffset: 8) == 4)
        #expect(program.instructionIndex(atCodeOffset: -1) == nil)
    }

    @Test("The memory is the next power of two")
    func memorySize() throws {
        for (uninitialized, size) in [(Int32(0), 4), (1, 8), (4, 8), (5, 16), (0x20000, 0x40000)] {
            var assembler = QVMAssembler()
            assembler.uninitializedSize = uninitialized
            assembler.add(4, 0)
            #expect(try QVMProgram(contents: assembler.contents, file: "vm/test.qvm").memorySize == size)
        }
    }

    @Test("A wrong header is refused")
    func badHeaders() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        let valid = assembler.contents
        #expect(Self.error(decoding: valid) == nil)
        #expect(Self.error(decoding: [])?.section == "header")
        #expect(Self.error(decoding: Array(valid.prefix(20)))?.section == "header")
        var changed = assembler
        changed.magic = 0x1272_1445
        #expect(Self.error(decoding: changed.contents)?.section == "header")
        changed = assembler
        changed.uninitializedSize = -1
        #expect(Self.error(decoding: changed.contents)?.section == "header")
        changed.uninitializedSize = .max
        #expect(Self.error(decoding: changed.contents)?.section == "header")
        for count in [Int32(0), -1, 6, .max] {
            changed = assembler
            changed.instructionCount = count
            #expect(Self.error(decoding: changed.contents)?.section == "header")
        }
        // Every field as the largest number, which no sum or offset may overflow on.
        for field in 2..<8 {
            var bytes = valid
            bytes.replaceSubrange((field * 4)..<(field * 4 + 4), with: [0xFF, 0xFF, 0xFF, 0x7F])
            #expect(Self.error(decoding: bytes) != nil, "field \(field)")
        }
    }

    @Test("A segment outside the file is refused")
    func badSegments() {
        var assembler = QVMAssembler()
        assembler.data = [1, 2, 3]
        assembler.add(3, 8)
        let contents = assembler.contents
        #expect(Self.error(decoding: Array(contents.dropLast()))?.section == "data")
        #expect(Self.error(decoding: Array(contents.prefix(34)))?.section == "data")
    }

    @Test("An instruction that can't work is refused where it is")
    func badInstructions() throws {
        let cases: [(opcode: UInt8, operand: QVMAssembler.Operand?, reason: String)] = [
            (60, nil, "unknown instruction 60"), (255, nil, "unknown instruction 255"),
            (11, 2, "a branch to instruction 2"), (26, -1, "a branch to instruction -1"),
            (3, 6, "ENTER with 6 bytes"), (4, -4, "LEAVE with -4 bytes"), (33, 9, "ARG with 9 bytes"),
        ]
        for (opcode, operand, reason) in cases {
            var assembler = QVMAssembler()
            assembler.add(6)
            assembler.add(opcode, operand)
            let error = try #require(Self.error(decoding: assembler.contents))
            #expect(error.reason == reason)
            #expect(error.section == "code")
        }
        // The code ends in the middle of an operand.
        var assembler = QVMAssembler()
        assembler.add(8, 1, width: 1)
        #expect(Self.error(decoding: assembler.contents)?.section == "code")
    }

    @Test("The checksum is the file's SHA-256")
    func checksum() throws {
        // From Python's hashlib, for a file that its own assembler made.
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "operations"), file: "")
        #expect(program.checksum == "5a7ed686b2417293fb5fa213131fa3ea6ea07b035a5affdca5b976eef9130440")
    }

    @Test(
        "The retail modules have the sizes that the design doc pins", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func retailModules() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let expected: [(module: VMModule, count: Int, segments: [Int], memory: Int, procedures: Int)] = [
            (.game, 146_672, [436_836, 8684, 24244, 1_420_188], 1 << 21, 856),
            (.clientGame, 99_903, [294_824, 9980, 20384, 3_856_588], 1 << 22, 506),
            (.userInterface, 79_994, [244_976, 11764, 21536, 520_196], 1 << 20, 575),
        ]
        for (module, count, sizes, memory, procedures) in expected {
            let contents = try #require(try files.contents(of: module.path))
            let program = try QVMProgram(contents: contents, file: module.path)
            let segments = program.segments
            #expect(program.instructionCount == count)
            #expect([segments.code, segments.data, segments.literals, segments.uninitialized] == sizes)
            #expect(program.memorySize == memory)
            #expect(program.procedures.count == procedures)
        }
    }
}
