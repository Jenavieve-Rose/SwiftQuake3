// SPDX-License-Identifier: GPL-2.0-or-later

extension Opcode {
    /// The names of the instructions in the order of their raw values, as id's assembler writes them.
    private static let mnemonics = [
        "UNDEF", "IGNORE", "BREAK", "ENTER", "LEAVE", "CALL", "PUSH", "POP", "CONST", "LOCAL", "JUMP", "EQ", "NE",
        "LTI", "LEI", "GTI", "GEI", "LTU", "LEU", "GTU", "GEU", "EQF", "NEF", "LTF", "LEF", "GTF", "GEF", "LOAD1",
        "LOAD2", "LOAD4", "STORE1", "STORE2", "STORE4", "ARG", "BLOCK_COPY", "SEX8", "SEX16", "NEGI", "ADD", "SUB",
        "DIVI", "DIVU", "MODI", "MODU", "MULI", "MULU", "BAND", "BOR", "BXOR", "BCOM", "LSH", "RSHI", "RSHU", "NEGF",
        "ADDF", "SUBF", "DIVF", "MULF", "CVIF", "CVFI",
    ]

    /// The name of the instruction in id's assembler, such as `LOAD4`.
    public var mnemonic: String { Self.mnemonics[Int(rawValue)] }

    /// A Boolean value that indicates whether the instruction compares two values and continues elsewhere.
    ///
    /// The operand of such an instruction is the number of another instruction.
    public var isBranch: Bool { Self.equal.rawValue...Self.greaterOrEqualFloat.rawValue ~= rawValue }

    /// The number of bytes of the operand in a `.qvm` file: 4, 1 or none.
    public var operandSize: Int {
        switch self {
        case .enter, .leave, .constant, .localAddress, .blockCopy, .equal, .notEqual, .less, .lessOrEqual, .greater,
            .greaterOrEqual, .lessUnsigned, .lessOrEqualUnsigned, .greaterUnsigned, .greaterOrEqualUnsigned,
            .equalFloat, .notEqualFloat, .lessFloat, .lessOrEqualFloat, .greaterFloat, .greaterOrEqualFloat:
            4
        case .argument: 1
        case .undefined, .ignore, .breakpoint, .call, .push, .pop, .jump, .load1, .load2, .load4, .store1, .store2,
            .store4, .signExtend8, .signExtend16, .negate, .add, .subtract, .divide, .divideUnsigned, .remainder,
            .remainderUnsigned, .multiply, .multiplyUnsigned, .and, .or, .exclusiveOr, .complement, .shiftLeft,
            .shiftRight, .shiftRightUnsigned, .negateFloat, .addFloat, .subtractFloat, .divideFloat, .multiplyFloat,
            .floatFromInteger, .integerFromFloat:
            0
        }
    }
}
