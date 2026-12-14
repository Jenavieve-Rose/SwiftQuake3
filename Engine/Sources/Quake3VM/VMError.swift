// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A fault that ended a call into a virtual machine.
///
/// ``VirtualMachine`` throws it when bytecode does something impossible, or when the host stopped the call. id's
/// release build checks almost none of this, and could read or write anywhere. The machine can be called again
/// afterwards. The engine ends the game with ``engineError``, as `ERR_DROP` did.
///
/// ```swift
/// do {
///     _ = try machine.call(8, arguments: [time])
/// } catch {
///     print(error)  // qagame, instruction 1234: division by zero
///     throw error.engineError
/// }
/// ```
public struct VMError: Error, Equatable, Sendable, CustomStringConvertible {
    /// What went wrong.
    public enum Reason: Error, Equatable, Sendable {
        /// A jump, a call or a return to something that is not an instruction of the program. It has the target.
        case invalidJump(Int32)

        /// Calls nested too deep for the program stack of `0x20000` bytes, or a frame larger than it.
        case programStackOverflow

        /// More than ``VirtualMachine/callLimit`` calls into the machine, each made while the one before waits.
        case nestedTooDeep

        /// More values on the operand stack than its 255.
        case operandStackOverflow

        /// A value taken from an empty operand stack.
        case operandStackUnderflow

        /// A call that returned with more or fewer values than one. It has their number.
        case unbalancedOperandStack(Int)

        /// A return that left the program stack in another place than the call found it.
        case unbalancedProgramStack

        /// An integer divided by zero, which stopped id's engine.
        case divisionByZero

        /// A block copy whose addresses or size are not multiples of four.
        case misalignedBlockCopy

        /// A system call that the host doesn't have. It has the number.
        case unknownSystemCall(Int32)

        /// A system call's argument that points outside the program's memory, or nowhere.
        case invalidAddress(Int32)

        /// More instructions than ``VirtualMachine/instructionBudget`` allows.
        case budgetExhausted

        /// The host's own reason to stop, such as the error that the program reported.
        case host(EngineError)
    }

    /// The module's name, such as `qagame`.
    public let module: String

    /// The number of the instruction that was running.
    public let programCounter: Int

    /// What went wrong.
    public let reason: Reason

    /// Creates an error.
    ///
    /// - Parameters:
    ///   - module: The module's name.
    ///   - programCounter: The number of the instruction that was running.
    ///   - reason: What went wrong.
    public init(module: String, programCounter: Int, reason: Reason) {
        self.module = module
        self.programCounter = programCounter
        self.reason = reason
    }

    /// The module, the instruction and the reason on one line, as the console shows them.
    public var description: String { "\(module), instruction \(programCounter): \(reason.text)" }

    /// The error that ends the game: the host's own unchanged, and any other as `ERR_DROP`.
    public var engineError: EngineError {
        if case .host(let error) = reason { return error }
        return .drop(description)
    }
}

extension VMError.Reason {
    /// The reason in a few words.
    fileprivate var text: String {
        switch self {
        case .invalidJump(let target): "a jump to \(target), which is no instruction"
        case .programStackOverflow: "the program stack is full"
        case .nestedTooDeep: "the module and its host call each other without end"
        case .operandStackOverflow: "the operand stack is full"
        case .operandStackUnderflow: "the operand stack is empty"
        case .unbalancedOperandStack(let count): "\(count) values on the operand stack at the end, not 1"
        case .unbalancedProgramStack: "a return to the wrong frame"
        case .divisionByZero: "division by zero"
        case .misalignedBlockCopy: "a block copy that is not aligned"
        case .unknownSystemCall(let number): "unknown system call \(number)"
        case .invalidAddress(let address): "a system call with the bad address \(address)"
        case .budgetExhausted: "too many instructions"
        case .host(let error): error.message
        }
    }
}
