// SPDX-License-Identifier: GPL-2.0-or-later

/// An assembler for small `.qvm` programs, so that tests need no game files.
///
/// Add instructions in order. ``label(_:)`` names the next instruction, and an operand can be a name that comes
/// later. Opcodes are written as id's assembler writes them, and the assembler takes any byte and any operand, so a
/// test can also make a program that is wrong.
///
/// ```swift
/// var assembler = QVMAssembler()
/// assembler.add(3, 8)       // ENTER 8
/// assembler.add(8, 42)      // CONST 42
/// assembler.add(4, 8)       // LEAVE 8
/// let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
/// ```
public struct QVMAssembler: Sendable {
    /// An instruction's operand.
    public enum Operand: Sendable, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral {
        /// A number.
        case number(Int32)

        /// The number of the instruction that has a name.
        case label(String)

        /// Creates an operand from a number.
        ///
        /// - Parameter value: The number.
        public init(integerLiteral value: Int32) { self = .number(value) }

        /// Creates an operand from the name of an instruction.
        ///
        /// - Parameter value: The name.
        public init(stringLiteral value: String) { self = .label(value) }
    }

    /// An instruction as it was added.
    private struct Line: Sendable {
        /// The instruction's byte.
        let opcode: UInt8

        /// Its operand, or `nil` for none.
        let operand: Operand?

        /// The number of bytes the operand takes.
        let width: Int
    }

    /// The first word of the file.
    public var magic: Int32 = 0x1272_1444

    /// The words of the data segment, which start at address 0.
    public var data: [Operand] = [0]

    /// The text that follows the data in memory.
    public var literals: [UInt8] = []

    /// The number of zero bytes after the literals, most of them for the program stack.
    public var uninitializedSize: Int32 = 0x20000

    /// The number of instructions that the header gives, or `nil` for the right one.
    public var instructionCount: Int32?

    /// The instructions.
    private var lines: [Line] = []

    /// The number of the instruction each name stands for.
    private var labels: [String: Int32] = [:]

    /// Creates an assembler with no instructions, one word of data and room for the stack.
    public init() {}

    /// Adds an instruction.
    ///
    /// ```swift
    /// assembler.add(10)           // JUMP
    /// assembler.add(11, "equal")  // EQ, to the instruction named `equal`
    /// ```
    ///
    /// - Parameters:
    ///   - opcode: The instruction's byte.
    ///   - operand: Its operand. Leave it out for an instruction without one.
    ///   - width: The size of the operand in bytes: 4, or 1 for `ARG`. Leave it out for the instruction's own.
    public mutating func add(_ opcode: UInt8, _ operand: Operand? = nil, width: Int? = nil) {
        lines.append(Line(opcode: opcode, operand: operand, width: width ?? (opcode == 33 ? 1 : 4)))
    }

    /// Names the next instruction.
    ///
    /// - Parameter name: The name.
    public mutating func label(_ name: String) { labels[name] = Int32(lines.count) }

    /// The file: the header, the code, the data and the literals.
    ///
    /// A name that no instruction has gives -1.
    ///
    /// - Complexity: O(*n*), where *n* is the size of the file.
    public var contents: [UInt8] {
        var code = ByteBuilder()
        for line in lines {
            code.append(line.opcode)
            guard let operand = line.operand else { continue }
            if line.width == 1 {
                code.append(UInt8(truncatingIfNeeded: number(operand)))
            } else {
                code.append(number(operand))
            }
        }
        var file = ByteBuilder()
        let count = instructionCount ?? Int32(lines.count)
        let codeSize = Int32(code.data.count)
        for field in [
            magic, count, 32, codeSize, 32 + codeSize, Int32(data.count * 4), Int32(literals.count),
            uninitializedSize,
        ] { file.append(field) }
        file.append(bytes: code.data)
        for word in data { file.append(number(word)) }
        file.append(bytes: literals)
        return [UInt8](file.data)
    }

    /// Returns the number that an operand stands for.
    ///
    /// - Parameter operand: The operand.
    /// - Returns: The number, or -1 for an unknown name.
    private func number(_ operand: Operand) -> Int32 {
        switch operand {
        case .number(let value): value
        case .label(let name): labels[name] ?? -1
        }
    }
}
