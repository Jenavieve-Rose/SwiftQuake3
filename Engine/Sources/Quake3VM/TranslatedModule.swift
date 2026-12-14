// SPDX-License-Identifier: GPL-2.0-or-later

/// Where a procedure of a translated module is called from.
///
/// Generated code passes one to every procedure. It is what the interpreter would know: the caller's frame, where
/// to return to, and how much of the operand stack is in use.
@frozen
public struct TranslatedCall: Sendable {
    /// The address of the caller's frame, which holds the return address.
    public let programStack: Int32

    /// The return address that the caller wrote there: a place in the code, or -1 for the engine.
    public let returnAddress: Int32

    /// The number of values on the operand stack below the call.
    public let operandDepth: Int32

    /// The number of translated procedures that are running.
    public let nesting: Int32

    /// Creates a call.
    ///
    /// - Parameters:
    ///   - programStack: The address of the caller's frame.
    ///   - returnAddress: The return address in that frame.
    ///   - operandDepth: The number of values on the operand stack below the call.
    ///   - nesting: The number of translated procedures that are running.
    @inlinable
    public init(programStack: Int32, returnAddress: Int32, operandDepth: Int32, nesting: Int32) {
        self.programStack = programStack
        self.returnAddress = returnAddress
        self.operandDepth = operandDepth
        self.nesting = nesting
    }

    /// Returns the call that a procedure called from here makes itself.
    ///
    /// - Parameters:
    ///   - frame: The address of that procedure's frame.
    ///   - returnAddress: The return address that it wrote there.
    ///   - depth: The number of its operands below the call.
    /// - Returns: The call.
    @inlinable
    public func inner(frame: Int32, returnAddress: Int32, depth: Int32) -> TranslatedCall {
        TranslatedCall(
            programStack: frame, returnAddress: returnAddress, operandDepth: operandDepth &+ depth,
            nesting: nesting &+ 1)
    }
}

/// A type that `q3tool vm translate` made from a program: the same bytecode as Swift (design decision D-16).
///
/// Generated types conform to it, and ``VirtualMachine`` calls them. Each procedure of the program is a function. It
/// keeps the operand stack in local variables, and goes to ``VMMemory`` and to the host just as the interpreter
/// does, so results and memory are the same to the last bit. For anything out of the ordinary it hands over to the
/// interpreter in the middle of the procedure, which then finds the fault.
///
/// ```swift
/// let machine = VirtualMachine(program: program, name: "ui", handler: handler, translation: QVM_ui_0123abcd.self)
/// ```
public protocol TranslatedModule: Sendable {
    /// The SHA-256 of the `.qvm` file it was made from, in lower-case hexadecimal digits.
    static var checksum: String { get }

    /// Runs the procedure that starts at an instruction.
    ///
    /// - Parameters:
    ///   - procedure: The number of the procedure's first instruction, or any other number the program called.
    ///   - machine: The machine that runs the module.
    ///   - call: Where it is called from.
    ///   - site: The number of the calling instruction, for an error.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` when the bytecode did something impossible or the host stopped it.
    static func call(
        _ procedure: Int32, in machine: inout VirtualMachine, _ call: TranslatedCall, site: Int32
    ) throws(VMError) -> Int32
}

extension TranslatedModule {
    /// Calls what the program computed, not named: a procedure, or a system call when it is negative.
    ///
    /// - Parameters:
    ///   - target: The number that the program calls.
    ///   - machine: The machine that runs the module.
    ///   - call: Where it is called from.
    ///   - site: The number of the calling instruction, for an error.
    /// - Returns: The result.
    /// - Throws: ``VMError`` when the bytecode did something impossible or the host stopped it.
    public static func callTarget(
        _ target: Int32, in machine: inout VirtualMachine, _ call: TranslatedCall, site: Int32
    ) throws(VMError) -> Int32 {
        guard target < 0 else { return try self.call(target, in: &machine, call, site: site) }
        return try machine.systemCall(target, programStack: call.programStack, site: site, nesting: call.nesting)
    }
}

/// A type that lists the translated modules of a target.
///
/// The target has the type, and the script that translates adds a file with its ``all``, which takes the place of
/// the empty one here. So the target compiles whether or not the player's modules were translated.
///
/// ```swift
/// public enum TranslatedModules: TranslatedModuleList {}
/// ```
public protocol TranslatedModuleList {}

extension TranslatedModuleList {
    /// No modules, for a target that nothing was translated into.
    public static var all: [any TranslatedModule.Type] { [] }
}

extension VirtualMachine {
    /// The number of translated procedures that can run inside one another.
    ///
    /// Each uses some of the thread's stack, and the engine's threads have 512 KB. Deeper calls are interpreted, which
    /// uses none. The retail modules nest about 20 deep.
    public static let nestingLimit: Int32 = 64

    /// Returns whether a translated procedure can run, for its first line.
    ///
    /// - Parameters:
    ///   - frame: The address of the procedure's own frame.
    ///   - operands: The most values the procedure puts on the operand stack.
    ///   - call: Where it is called from.
    /// - Returns: `true` if both stacks have room; `false` if the interpreter must run it.
    @inlinable
    public func hasRoom(frame: Int32, operands: Int32, _ call: TranslatedCall) -> Bool {
        frame > stackBottom && frame <= call.programStack && call.operandDepth &+ operands < 256
            && call.nesting < Self.nestingLimit
    }

    /// Ends a translated procedure.
    ///
    /// - Parameters:
    ///   - result: The procedure's result.
    ///   - site: The number of the instruction that returns.
    ///   - frame: The address of the procedure's frame.
    ///   - call: Where it is called from.
    /// - Returns: The result. When the program wrote over its return address, the interpreter goes on from here, and
    ///   the answer is what that gives.
    /// - Throws: ``VMError`` as ``call(_:arguments:)`` does.
    @inlinable
    public mutating func leave(
        with result: Int32, at site: Int32, frame: Int32, _ call: TranslatedCall
    ) throws(VMError) -> Int32 {
        guard memory.readInt32(at: call.programStack) == call.returnAddress else {
            return try interpret(from: site, frame: frame, operands: [result], call)
        }
        return result
    }

    /// Goes on in the interpreter after a jump to an instruction that the translator didn't foresee.
    ///
    /// - Parameters:
    ///   - target: The number that the program jumps to.
    ///   - site: The number of the instruction that jumps.
    ///   - frame: The address of the procedure's frame.
    ///   - operands: The values on the operand stack.
    ///   - call: Where the procedure is called from.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` as ``call(_:arguments:)`` does, and when there is no such instruction.
    public mutating func jump(
        to target: Int32, at site: Int32, frame: Int32, operands: [Int32], _ call: TranslatedCall
    ) throws(VMError) -> Int32 {
        guard target >= 0, target < program.instructionCount else { throw fault(.invalidJump(target), at: site) }
        return try interpret(from: target, frame: frame, operands: operands, leftover: target, call)
    }

    /// Runs a whole procedure in the interpreter, for a translated module.
    ///
    /// - Parameters:
    ///   - procedure: The number of its first instruction.
    ///   - call: Where it is called from.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` as ``call(_:arguments:)`` does.
    public mutating func interpret(_ procedure: Int32, _ call: TranslatedCall) throws(VMError) -> Int32 {
        // The call itself took the procedure's number from the slot that the result goes to.
        try interpret(from: procedure, frame: call.programStack, operands: [], leftover: procedure, call)
    }

    /// Runs a procedure that a translated module doesn't have, or reports that there is none.
    ///
    /// - Parameters:
    ///   - procedure: The number that the program called.
    ///   - call: Where it is called from.
    ///   - site: The number of the calling instruction.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` as ``call(_:arguments:)`` does.
    public mutating func interpretUnknown(
        _ procedure: Int32, _ call: TranslatedCall, site: Int32
    ) throws(VMError) -> Int32 {
        guard procedure >= 0, procedure < program.instructionCount else {
            throw fault(.invalidJump(procedure), at: site)
        }
        return try interpret(procedure, call)
    }
}
