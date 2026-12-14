// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// One instruction of a program, with its operand.
///
/// ``QVMProgram`` makes them from a file. The operand of a branch is the number of an instruction of the same
/// program, which has been checked.
///
/// ```swift
/// QVMInstruction(opcode: .constant, operand: 7).description  // "CONST 7"
/// ```
public struct QVMInstruction: Equatable, Sendable, CustomStringConvertible {
    /// What the instruction does.
    public let opcode: Opcode

    /// The number that came with it, or zero for an instruction without one.
    public let operand: Int32

    /// Creates an instruction.
    ///
    /// - Parameters:
    ///   - opcode: What it does.
    ///   - operand: Its number. Leave it out for an instruction without one.
    public init(opcode: Opcode, operand: Int32 = 0) {
        self.opcode = opcode
        self.operand = operand
    }

    /// The instruction as id's assembler writes it, with its operand if it has one.
    public var description: String {
        opcode.operandSize == 0 ? opcode.mnemonic : "\(opcode.mnemonic) \(operand)"
    }
}

/// A `.qvm` file: the bytecode of a game module, and the memory it starts with (`vmHeader_t`, `qfiles.h`).
///
/// ``init(contents:file:)`` decodes the whole file once. It checks every instruction and every branch, so the code
/// that runs the program needs no checks there. A program never changes, and any number of ``VirtualMachine``s can
/// run it.
///
/// Instructions have two numbers. The program itself counts them, and ``instructions`` is in that order. The
/// return addresses that calls leave in memory count bytes of code, as in id's interpreter, so that memory is
/// equal to the last byte: ``codeOffsets`` and ``instructionIndex(atCodeOffset:)`` convert.
///
/// ```swift
/// let program = try QVMProgram(contents: bytes, file: "vm/ui.qvm")
/// program.instructionCount  // 79994
/// program.memorySize        // 1048576
/// ```
public struct QVMProgram: Sendable {
    /// The sizes of a file's parts, in bytes.
    public struct Segments: Equatable, Sendable {
        /// The bytecode.
        public let code: Int

        /// The words that the program's variables start with.
        public let data: Int

        /// The program's literal text, which follows the data in memory.
        public let literals: Int

        /// The variables that start as zero, and the program stack at their end.
        public let uninitialized: Int
    }

    /// The first word of every file (`VM_MAGIC`).
    public static let magic: Int32 = 0x1272_1444

    /// The most memory a program can ask for, in bytes.
    ///
    /// id's has no limit but that of the hunk. The retail modules use up to 4 MB.
    public static let memoryLimit = 1 << 26

    /// The file's path in the game's folders, such as `vm/ui.qvm`.
    public let file: String

    /// The sizes of the file's parts.
    public let segments: Segments

    /// The instructions, and after the last one a ``Opcode/undefined`` that ends a run past the end.
    let instructions: [QVMInstruction]

    /// Where each instruction starts in the code, in bytes, and at the end the code's size.
    let codeOffsets: [Int32]

    /// The number of the instruction that starts at each byte of the code, or -1 in the middle of one.
    private let indexesByOffset: [Int32]

    /// What memory starts with: the data, then the literals.
    ///
    /// Everything after them is zero.
    let initialMemory: [UInt8]

    /// The SHA-256 of the whole file, in lower-case hexadecimal digits.
    ///
    /// A translated module is used only for the file it was made from, which this identifies.
    public let checksum: String

    /// The number of instructions.
    public var instructionCount: Int { instructions.count - 1 }

    /// The size of the program's memory in bytes: its data, literals and variables, rounded up to a power of two.
    ///
    /// The rounding lets a mask keep every address inside.
    public var memorySize: Int {
        let used = segments.data + segments.literals + segments.uninitialized
        return used <= 1 ? 1 : 1 << (Int.bitWidth - (used - 1).leadingZeroBitCount)
    }

    /// Decodes a file (`VM_Create` and `VM_PrepareInterpreter`).
    ///
    /// id's loader checks only the header. This one refuses what its interpreter would stumble over later.
    ///
    /// - Parameters:
    ///   - contents: The file's bytes.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the header is wrong, with the section `header`, when a part lies outside
    ///   the file, or when an instruction is unknown, has an impossible operand, or branches out of the program.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        let reader = BinaryReader(contents, file: file)
        let header = try Header(reader)
        self.file = file
        segments = header.segments
        var data = try reader.section("data", at: header.dataOffset, count: segments.data + segments.literals)
        initialMemory = try data.readBytes(segments.data + segments.literals)
        var code = try reader.section("code", at: header.codeOffset, count: segments.code)
        (instructions, codeOffsets) = try Self.decode(header.instructionCount, from: &code)
        var indexes = [Int32](repeating: -1, count: segments.code + 1)
        for (index, offset) in codeOffsets.dropLast().enumerated() { indexes[Int(offset)] = Int32(index) }
        indexesByOffset = indexes
        checksum = ProgramChecksum.sha256(of: contents)
    }

    /// Returns the number of the instruction that starts at a place in the code.
    ///
    /// ```swift
    /// program.instructionIndex(atCodeOffset: 5)  // 1, when the first instruction has an operand
    /// ```
    ///
    /// - Parameter offset: The distance in bytes from the start of the code.
    /// - Returns: The number, or `nil` when no instruction starts there.
    public func instructionIndex(atCodeOffset offset: Int32) -> Int? {
        guard offset >= 0, offset < indexesByOffset.count else { return nil }
        let index = indexesByOffset[Int(offset)]
        return index < 0 ? nil : Int(index)
    }

    /// Returns an instruction by its number.
    ///
    /// - Parameter index: The number, from zero to one less than ``instructionCount``.
    /// - Returns: The instruction.
    public subscript(index: Int) -> QVMInstruction { instructions[index] }
}

extension QVMProgram {
    /// The first 32 bytes of a file.
    private struct Header {
        /// The number of instructions.
        let instructionCount: Int

        /// Where the code starts in the file.
        let codeOffset: Int

        /// Where the data starts in the file.
        ///
        /// The literals follow it.
        let dataOffset: Int

        /// The sizes of the parts.
        let segments: Segments

        /// Reads a header and makes id's checks.
        ///
        /// - Parameter file: A reader at the start of the file.
        /// - Throws: `MalformedDataError` when the file is too short, isn't a program or has an impossible size.
        init(_ file: BinaryReader) throws(MalformedDataError) {
            var header = try file.section("header", at: 0, count: min(32, file.remaining))
            let magic = try header.read(Int32.self)
            guard magic == QVMProgram.magic else { throw header.malformed("the magic number is \(magic)") }
            var fields: [Int] = []
            for _ in 0..<7 { fields.append(Int(try header.read(Int32.self))) }
            instructionCount = fields[0]
            codeOffset = fields[1]
            dataOffset = fields[3]
            segments = Segments(code: fields[2], data: fields[4], literals: fields[5], uninitialized: fields[6])
            guard segments.code > 0, (1...segments.code).contains(instructionCount), segments.data >= 0,
                segments.literals >= 0, segments.uninitialized >= 0,
                segments.data + segments.literals + segments.uninitialized <= QVMProgram.memoryLimit
            else { throw header.malformed("the sizes are impossible") }
        }
    }

    /// Decodes the instructions.
    ///
    /// - Parameters:
    ///   - count: How many there are.
    ///   - code: A reader over the code.
    /// - Returns: The instructions with one more at the end, and where each starts.
    /// - Throws: `MalformedDataError` at the first bad instruction.
    private static func decode(
        _ count: Int, from code: inout BinaryReader
    ) throws(MalformedDataError) -> ([QVMInstruction], [Int32]) {
        var instructions: [QVMInstruction] = []
        var offsets: [Int32] = []
        instructions.reserveCapacity(count + 1)
        offsets.reserveCapacity(count + 1)
        let start = code.offset
        for _ in 0..<count {
            offsets.append(Int32(code.offset - start))
            let byte = try code.read(UInt8.self)
            guard let opcode = Opcode(rawValue: byte) else { throw code.malformed("unknown instruction \(byte)") }
            let operand =
                switch opcode.operandSize {
                case 4: try code.read(Int32.self)
                case 1: Int32(try code.read(UInt8.self))
                default: Int32(0)
                }
            try check(operand, of: opcode, count: count, code)
            instructions.append(QVMInstruction(opcode: opcode, operand: operand))
        }
        offsets.append(Int32(code.offset - start))
        instructions.append(QVMInstruction(opcode: .undefined))
        return (instructions, offsets)
    }

    /// Checks an operand that has limits.
    ///
    /// - Parameters:
    ///   - operand: The operand.
    ///   - opcode: The instruction it came with.
    ///   - count: The number of instructions, which a branch must stay below.
    ///   - code: The reader, for the error's place.
    /// - Throws: `MalformedDataError` when a branch leaves the program, or a frame isn't made of whole words.
    private static func check(
        _ operand: Int32, of opcode: Opcode, count: Int, _ code: BinaryReader
    ) throws(MalformedDataError) {
        if opcode.isBranch {
            guard operand >= 0, operand < count else { throw code.malformed("a branch to instruction \(operand)") }
        } else if [.enter, .leave, .argument].contains(opcode) {
            guard operand >= 0, operand % 4 == 0 else {
                throw code.malformed("\(opcode.mnemonic) with \(operand) bytes")
            }
        }
    }
}
