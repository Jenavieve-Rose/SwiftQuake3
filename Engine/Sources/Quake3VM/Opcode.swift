// SPDX-License-Identifier: GPL-2.0-or-later

/// An instruction of the virtual machine (`opcode_t`, `vm_local.h`).
///
/// The raw value is the instruction's byte in a `.qvm` file. Most instructions take their values from the operand
/// stack and push their result there. Where one takes two, the first is the one that was pushed first.
/// ``operandSize`` says how many bytes follow the byte of the instruction itself.
///
/// ```swift
/// Opcode(rawValue: 3)        // .enter
/// Opcode.enter.mnemonic      // "ENTER"
/// Opcode.enter.operandSize   // 4
/// ```
public enum Opcode: UInt8, CaseIterable, Sendable {
    /// Nothing. A valid program has none (`OP_UNDEF`).
    case undefined

    /// Nothing (`OP_IGNORE`).
    case ignore

    /// A stop for a debugger, which does nothing here (`OP_BREAK`).
    case breakpoint

    /// Begins a procedure: makes room for its frame, whose size in bytes is the operand (`OP_ENTER`).
    case enter

    /// Ends a procedure: gives the frame's room back and returns to the caller (`OP_LEAVE`).
    case leave

    /// Takes an instruction number and calls the procedure there, or the host when it is negative (`OP_CALL`).
    case call

    /// Makes room for a value without setting it, for a procedure that returns nothing (`OP_PUSH`).
    case push

    /// Drops a value (`OP_POP`).
    case pop

    /// Pushes the operand (`OP_CONST`).
    case constant

    /// Pushes the address of a local variable, the operand bytes into the frame (`OP_LOCAL`).
    case localAddress

    /// Takes an instruction number and continues there (`OP_JUMP`).
    case jump

    /// Continues at the operand when two integers are equal (`OP_EQ`).
    case equal

    /// Continues at the operand when two integers differ (`OP_NE`).
    case notEqual

    /// Continues at the operand when the first of two signed integers is less (`OP_LTI`).
    case less

    /// Continues at the operand when the first of two signed integers is less or equal (`OP_LEI`).
    case lessOrEqual

    /// Continues at the operand when the first of two signed integers is greater (`OP_GTI`).
    case greater

    /// Continues at the operand when the first of two signed integers is greater or equal (`OP_GEI`).
    case greaterOrEqual

    /// Continues at the operand when the first of two unsigned integers is less (`OP_LTU`).
    case lessUnsigned

    /// Continues at the operand when the first of two unsigned integers is less or equal (`OP_LEU`).
    case lessOrEqualUnsigned

    /// Continues at the operand when the first of two unsigned integers is greater (`OP_GTU`).
    case greaterUnsigned

    /// Continues at the operand when the first of two unsigned integers is greater or equal (`OP_GEU`).
    case greaterOrEqualUnsigned

    /// Continues at the operand when two floats are equal (`OP_EQF`).
    case equalFloat

    /// Continues at the operand when two floats differ (`OP_NEF`).
    case notEqualFloat

    /// Continues at the operand when the first of two floats is less (`OP_LTF`).
    case lessFloat

    /// Continues at the operand when the first of two floats is less or equal (`OP_LEF`).
    case lessOrEqualFloat

    /// Continues at the operand when the first of two floats is greater (`OP_GTF`).
    case greaterFloat

    /// Continues at the operand when the first of two floats is greater or equal (`OP_GEF`).
    case greaterOrEqualFloat

    /// Replaces an address by the byte there (`OP_LOAD1`).
    case load1

    /// Replaces an address by the two bytes there, as an unsigned number (`OP_LOAD2`).
    case load2

    /// Replaces an address by the four bytes there (`OP_LOAD4`).
    case load4

    /// Takes an address and a value, and writes the lowest byte (`OP_STORE1`).
    case store1

    /// Takes an address and a value, and writes the lowest two bytes (`OP_STORE2`).
    case store2

    /// Takes an address and a value, and writes it (`OP_STORE4`).
    case store4

    /// Takes a value and writes it into the frame as a call's argument, the operand bytes in (`OP_ARG`).
    case argument

    /// Takes two addresses and copies as many bytes as the operand says from the second to the first (`OP_BLOCK_COPY`).
    case blockCopy

    /// Extends the sign of the lowest byte (`OP_SEX8`).
    case signExtend8

    /// Extends the sign of the lowest two bytes (`OP_SEX16`).
    case signExtend16

    /// Negates an integer (`OP_NEGI`).
    case negate

    /// Adds two integers (`OP_ADD`).
    case add

    /// Subtracts the second integer from the first (`OP_SUB`).
    case subtract

    /// Divides a signed integer, and drops the fraction (`OP_DIVI`).
    case divide

    /// Divides an unsigned integer (`OP_DIVU`).
    case divideUnsigned

    /// Gives the remainder of a signed division, with the dividend's sign (`OP_MODI`).
    case remainder

    /// Gives the remainder of an unsigned division (`OP_MODU`).
    case remainderUnsigned

    /// Multiplies two signed integers (`OP_MULI`).
    case multiply

    /// Multiplies two unsigned integers (`OP_MULU`).
    case multiplyUnsigned

    /// Gives the bits set in both integers (`OP_BAND`).
    case and

    /// Gives the bits set in either integer (`OP_BOR`).
    case or

    /// Gives the bits set in only one integer (`OP_BXOR`).
    case exclusiveOr

    /// Inverts an integer's bits (`OP_BCOM`).
    case complement

    /// Shifts the first integer left by the second (`OP_LSH`).
    case shiftLeft

    /// Shifts the first integer right by the second, keeping its sign (`OP_RSHI`).
    case shiftRight

    /// Shifts the first integer right by the second, filling with zeros (`OP_RSHU`).
    case shiftRightUnsigned

    /// Negates a float (`OP_NEGF`).
    case negateFloat

    /// Adds two floats (`OP_ADDF`).
    case addFloat

    /// Subtracts the second float from the first (`OP_SUBF`).
    case subtractFloat

    /// Divides the first float by the second (`OP_DIVF`).
    case divideFloat

    /// Multiplies two floats (`OP_MULF`).
    case multiplyFloat

    /// Converts a signed integer to a float (`OP_CVIF`).
    case floatFromInteger

    /// Converts a float to a signed integer, and drops the fraction (`OP_CVFI`).
    case integerFromFloat
}
