// SPDX-License-Identifier: GPL-2.0-or-later

/// What an instruction does with the operand stack and which function does the rest, for the translator.
///
/// The text is the name of a function of ``VMMemory`` or ``VMArithmetic``, the same ones the interpreter calls. So
/// both ways to run a program share every detail of C's arithmetic.
///
/// ```swift
/// Opcode.add.role    // .binary("add")
/// Opcode.load4.role  // .load("readInt32")
/// ```
enum OpcodeRole: Equatable, Sendable {
    /// Does nothing.
    case noOperation

    /// Begins a procedure and makes its frame.
    case enter

    /// Ends a procedure with the one value on the stack as its result.
    case leave

    /// Replaces a target by the result of calling it.
    case call

    /// Uncovers whatever is in the next slot of the stack.
    case push

    /// Takes a value away.
    case pop

    /// Puts its operand on the stack.
    case constant

    /// Puts an address in the frame on the stack.
    case localAddress

    /// Takes a target and goes on there.
    case jump

    /// Takes two values and goes on at its operand if a function of them is true.
    case branch(String)

    /// Replaces an address by what a function reads there.
    case load(String)

    /// Takes an address and a value, which a function writes there.
    case store(String)

    /// Takes a value and writes it into the frame, for the procedure that is called next.
    case argument

    /// Takes two addresses and copies a block from the second to the first.
    case blockCopy

    /// Replaces a value by a function of it.
    case unary(String)

    /// Replaces two values by a function of them.
    case binary(String)

    /// Replaces two values by a function of them that needs the second not to be zero.
    case division(String)

    /// The number of values that the instruction needs on the stack.
    var operandCount: Int {
        switch self {
        case .noOperation, .enter, .push, .constant, .localAddress: 0
        case .leave, .call, .pop, .jump, .load, .argument, .unary: 1
        case .branch, .store, .blockCopy, .binary, .division: 2
        }
    }

    /// The number of values that it leaves in their place.
    var resultCount: Int {
        switch self {
        case .call, .push, .constant, .localAddress, .load, .unary, .binary, .division: 1
        case .noOperation, .enter, .leave, .pop, .jump, .branch, .store, .argument, .blockCopy: 0
        }
    }
}

extension Opcode {
    /// What the instruction does with the operand stack, and the function that does the rest.
    var role: OpcodeRole {
        switch self {
        case .undefined, .ignore, .breakpoint: .noOperation
        case .enter: .enter
        case .leave: .leave
        case .call: .call
        case .push: .push
        case .pop: .pop
        case .constant: .constant
        case .localAddress: .localAddress
        case .jump: .jump
        case .argument: .argument
        case .blockCopy: .blockCopy
        case .equal: .branch("isEqual")
        case .notEqual: .branch("isNotEqual")
        case .less: .branch("isLess")
        case .lessOrEqual: .branch("isLessOrEqual")
        case .greater: .branch("isGreater")
        case .greaterOrEqual: .branch("isGreaterOrEqual")
        case .lessUnsigned: .branch("isLessUnsigned")
        case .lessOrEqualUnsigned: .branch("isLessOrEqualUnsigned")
        case .greaterUnsigned: .branch("isGreaterUnsigned")
        case .greaterOrEqualUnsigned: .branch("isGreaterOrEqualUnsigned")
        case .equalFloat: .branch("isEqualFloat")
        case .notEqualFloat: .branch("isNotEqualFloat")
        case .lessFloat: .branch("isLessFloat")
        case .lessOrEqualFloat: .branch("isLessOrEqualFloat")
        case .greaterFloat: .branch("isGreaterFloat")
        case .greaterOrEqualFloat: .branch("isGreaterOrEqualFloat")
        case .load1: .load("readUInt8")
        case .load2: .load("readUInt16")
        case .load4: .load("readInt32")
        case .store1: .store("writeInt8")
        case .store2: .store("writeInt16")
        case .store4: .store("writeInt32")
        case .signExtend8: .unary("signExtend8")
        case .signExtend16: .unary("signExtend16")
        case .negate: .unary("negate")
        case .complement: .unary("complement")
        case .negateFloat: .unary("negateFloat")
        case .floatFromInteger: .unary("floatFromInteger")
        case .integerFromFloat: .unary("integerFromFloat")
        case .add: .binary("add")
        case .subtract: .binary("subtract")
        case .multiply: .binary("multiply")
        case .and: .binary("and")
        case .or: .binary("or")
        case .exclusiveOr: .binary("exclusiveOr")
        case .shiftLeft: .binary("shiftLeft")
        case .shiftRight: .binary("shiftRight")
        case .shiftRightUnsigned: .binary("shiftRightUnsigned")
        case .addFloat: .binary("addFloat")
        case .subtractFloat: .binary("subtractFloat")
        case .divideFloat: .binary("divideFloat")
        case .multiplyFloat: .binary("multiplyFloat")
        case .multiplyUnsigned: .binary("multiply")
        case .divide: .division("divide")
        case .divideUnsigned: .division("divideUnsigned")
        case .remainder: .division("remainder")
        case .remainderUnsigned: .division("remainderUnsigned")
        }
    }
}
