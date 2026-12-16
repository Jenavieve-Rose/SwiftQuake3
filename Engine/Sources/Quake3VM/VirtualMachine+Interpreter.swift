// SPDX-License-Identifier: GPL-2.0-or-later

extension VirtualMachine {
    /// Runs a procedure from any instruction until it returns (`VM_CallInterpreted`).
    ///
    /// - Parameters:
    ///   - start: The number of the instruction to begin at.
    ///   - frame: The address of the frame at that instruction: the caller's, for a procedure's first one.
    ///   - operands: The values the procedure has on the operand stack by then.
    ///   - leftover: What the slot above them holds, for a procedure that returns without setting a value.
    ///   - call: Where the procedure is called from.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` when an instruction does something impossible or the host stops the call.
    public mutating func interpret(
        from start: Int32, frame: Int32, operands: [Int32], leftover: Int32 = 0, _ call: TranslatedCall
    ) throws(VMError) -> Int32 {
        var stack = OperandStack()
        stack.top = Int(call.operandDepth)
        for value in operands { stack.push(value) }
        stack[below: -1] = leftover
        if instructionBudget == nil, instructionCounts == nil {
            return try run(Unmetered.self, from: Int(start), frame: frame, &stack, call)
        }
        return try run(Metered.self, from: Int(start), frame: frame, &stack, call)
    }

    // This function is longer than the project's limit because the dispatch of all 60 instructions is one `switch`
    // (design doc, section 5.2). What a family of instructions shares is in the functions below it.

    /// Executes instructions until the procedure returns to its caller.
    ///
    /// - Parameters:
    ///   - meter: What to do for each instruction before it runs.
    ///   - start: The number of the first instruction.
    ///   - frame: The address of the frame at that instruction.
    ///   - stack: The operand stack.
    ///   - call: Where the procedure is called from.
    /// - Returns: The procedure's result.
    /// - Throws: ``VMError`` as ``call(_:arguments:)`` does.
    private mutating func run<Meter: InstructionMeter>(
        _ meter: Meter.Type, from start: Int, frame: Int32, _ stack: inout OperandStack, _ call: TranslatedCall
    ) throws(VMError) -> Int32 {
        let instructions = program.instructions
        var next = start
        var frame = frame
        while true {
            let current = next
            next &+= 1
            try Meter.count(current, in: &self)
            let operand = instructions[current].operand
            switch instructions[current].opcode {
            case .undefined, .ignore, .breakpoint:
                // id's interpreter has no case for the first two and goes on.
                guard current < program.instructionCount else {
                    throw fault(.invalidJump(Int32(current)), at: Int32(current))
                }
            case .enter:
                frame &-= operand
                guard frame > stackBottom else { throw fault(.programStackOverflow, at: Int32(current)) }
            case .leave:
                frame &+= operand
                let address = memory.readInt32(at: frame)
                if frame == call.programStack, address == call.returnAddress {
                    let depth = stack.top - Int(call.operandDepth)
                    guard depth == 1 else { throw fault(.unbalancedOperandStack(depth), at: Int32(current)) }
                    return stack[below: 0]
                }
                next = try returnTarget(address, frame: frame, call, at: current)
            case .call: next = try enterCall(&stack, frame: frame, nesting: call.nesting, at: current)
            case .push: stack.top &+= 1
            case .pop: stack.top &-= 1
            case .constant: stack.push(operand)
            case .localAddress: stack.push(frame &+ operand)
            case .jump:
                next = try jumpTarget(stack[below: 0], at: current)
                stack.top &-= 1
            case .equal: Self.branch(&stack, &next, to: operand, VMArithmetic.isEqual)
            case .notEqual: Self.branch(&stack, &next, to: operand, VMArithmetic.isNotEqual)
            case .less: Self.branch(&stack, &next, to: operand, VMArithmetic.isLess)
            case .lessOrEqual: Self.branch(&stack, &next, to: operand, VMArithmetic.isLessOrEqual)
            case .greater: Self.branch(&stack, &next, to: operand, VMArithmetic.isGreater)
            case .greaterOrEqual: Self.branch(&stack, &next, to: operand, VMArithmetic.isGreaterOrEqual)
            case .lessUnsigned: Self.branch(&stack, &next, to: operand, VMArithmetic.isLessUnsigned)
            case .lessOrEqualUnsigned: Self.branch(&stack, &next, to: operand, VMArithmetic.isLessOrEqualUnsigned)
            case .greaterUnsigned: Self.branch(&stack, &next, to: operand, VMArithmetic.isGreaterUnsigned)
            case .greaterOrEqualUnsigned:
                Self.branch(&stack, &next, to: operand, VMArithmetic.isGreaterOrEqualUnsigned)
            case .equalFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isEqualFloat)
            case .notEqualFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isNotEqualFloat)
            case .lessFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isLessFloat)
            case .lessOrEqualFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isLessOrEqualFloat)
            case .greaterFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isGreaterFloat)
            case .greaterOrEqualFloat: Self.branch(&stack, &next, to: operand, VMArithmetic.isGreaterOrEqualFloat)
            case .load1: stack[below: 0] = memory.readUInt8(at: stack[below: 0])
            case .load2: stack[below: 0] = memory.readUInt16(at: stack[below: 0])
            case .load4: stack[below: 0] = memory.readInt32(at: stack[below: 0])
            case .store1:
                memory.writeInt8(stack[below: 0], at: stack[below: 1])
                stack.top &-= 2
            case .store2:
                memory.writeInt16(stack[below: 0], at: stack[below: 1])
                stack.top &-= 2
            case .store4:
                memory.writeInt32(stack[below: 0], at: stack[below: 1])
                stack.top &-= 2
            case .argument:
                memory.writeInt32(stack[below: 0], at: frame &+ operand)
                stack.top &-= 1
            case .blockCopy:
                guard memory.copyBlock(operand, from: stack[below: 0], to: stack[below: 1]) else {
                    throw fault(.misalignedBlockCopy, at: Int32(current))
                }
                stack.top &-= 2
            case .signExtend8: stack[below: 0] = VMArithmetic.signExtend8(stack[below: 0])
            case .signExtend16: stack[below: 0] = VMArithmetic.signExtend16(stack[below: 0])
            case .negate: stack[below: 0] = VMArithmetic.negate(stack[below: 0])
            case .add: Self.combine(&stack, VMArithmetic.add)
            case .subtract: Self.combine(&stack, VMArithmetic.subtract)
            case .divide: try divide(&stack, VMArithmetic.divide, at: current)
            case .divideUnsigned: try divide(&stack, VMArithmetic.divideUnsigned, at: current)
            case .remainder: try divide(&stack, VMArithmetic.remainder, at: current)
            case .remainderUnsigned: try divide(&stack, VMArithmetic.remainderUnsigned, at: current)
            case .multiply, .multiplyUnsigned: Self.combine(&stack, VMArithmetic.multiply)
            case .and: Self.combine(&stack, VMArithmetic.and)
            case .or: Self.combine(&stack, VMArithmetic.or)
            case .exclusiveOr: Self.combine(&stack, VMArithmetic.exclusiveOr)
            case .complement: stack[below: 0] = VMArithmetic.complement(stack[below: 0])
            case .shiftLeft: Self.combine(&stack, VMArithmetic.shiftLeft)
            case .shiftRight: Self.combine(&stack, VMArithmetic.shiftRight)
            case .shiftRightUnsigned: Self.combine(&stack, VMArithmetic.shiftRightUnsigned)
            case .negateFloat: stack[below: 0] = VMArithmetic.negateFloat(stack[below: 0])
            case .addFloat: Self.combine(&stack, VMArithmetic.addFloat)
            case .subtractFloat: Self.combine(&stack, VMArithmetic.subtractFloat)
            case .divideFloat: Self.combine(&stack, VMArithmetic.divideFloat)
            case .multiplyFloat: Self.combine(&stack, VMArithmetic.multiplyFloat)
            case .floatFromInteger: stack[below: 0] = VMArithmetic.floatFromInteger(stack[below: 0])
            case .integerFromFloat: stack[below: 0] = VMArithmetic.integerFromFloat(stack[below: 0])
            }
            guard UInt(bitPattern: stack.top) < OperandStack.capacity else {
                throw fault(stack.top < 0 ? .operandStackUnderflow : .operandStackOverflow, at: Int32(current))
            }
        }
    }

    /// Takes two values and goes on elsewhere if a comparison of them holds.
    ///
    /// - Parameters:
    ///   - stack: The operand stack.
    ///   - next: The number of the next instruction, which changes if the comparison holds.
    ///   - target: The number of the instruction to go on at.
    ///   - comparison: The comparison, of the value pushed first with the one on top.
    @inline(__always)
    private static func branch(
        _ stack: inout OperandStack, _ next: inout Int, to target: Int32, _ comparison: (Int32, Int32) -> Bool
    ) {
        if comparison(stack[below: 1], stack[below: 0]) { next = Int(target) }
        stack.top &-= 2
    }

    /// Replaces two values by what an operation makes of them.
    ///
    /// - Parameters:
    ///   - stack: The operand stack.
    ///   - operation: The operation, on the value pushed first and the one on top.
    @inline(__always)
    private static func combine(_ stack: inout OperandStack, _ operation: (Int32, Int32) -> Int32) {
        stack[below: 1] = operation(stack[below: 1], stack[below: 0])
        stack.top &-= 1
    }

    /// Replaces two values by what a division makes of them.
    ///
    /// - Parameters:
    ///   - stack: The operand stack.
    ///   - operation: The division, of the value pushed first by the one on top.
    ///   - site: The number of the instruction.
    /// - Throws: ``VMError`` when the value on top is zero.
    @inline(__always)
    private func divide(
        _ stack: inout OperandStack, _ operation: (Int32, Int32) -> Int32, at site: Int
    ) throws(VMError) {
        guard stack[below: 0] != 0 else { throw fault(.divisionByZero, at: Int32(site)) }
        Self.combine(&stack, operation)
    }

    /// Returns the instruction that the program jumps to or calls.
    ///
    /// - Parameters:
    ///   - target: The number the program gave.
    ///   - site: The number of the instruction that jumps.
    /// - Returns: The instruction's number.
    /// - Throws: ``VMError`` when there is no such instruction.
    private func jumpTarget(_ target: Int32, at site: Int) throws(VMError) -> Int {
        guard target >= 0, target < program.instructionCount else {
            throw fault(.invalidJump(target), at: Int32(site))
        }
        return Int(target)
    }

    /// Returns the instruction that a procedure inside this run returns to.
    ///
    /// - Parameters:
    ///   - address: The return address, a place in the code.
    ///   - frame: The address of the frame it returns to.
    ///   - call: Where the run itself was called from.
    ///   - site: The number of the instruction that returns.
    /// - Returns: The instruction's number.
    /// - Throws: ``VMError`` when the address is no instruction, or the frame is above the run's own.
    private func returnTarget(
        _ address: Int32, frame: Int32, _ call: TranslatedCall, at site: Int
    ) throws(VMError) -> Int {
        guard let target = program.instructionIndex(atCodeOffset: address), target < program.instructionCount else {
            throw fault(.invalidJump(address), at: Int32(site))
        }
        guard frame <= call.programStack else { throw fault(.unbalancedProgramStack, at: Int32(site)) }
        return target
    }

    /// Takes a target, writes the return address and goes there, or lets the host answer (`OP_CALL`).
    ///
    /// - Parameters:
    ///   - stack: The operand stack.
    ///   - frame: The address of the caller's frame.
    ///   - nesting: The number of translated procedures that are running.
    ///   - site: The number of the calling instruction.
    /// - Returns: The number of the next instruction.
    /// - Throws: ``VMError`` when there is no such procedure, or with the host's reason.
    @inline(__always)
    private mutating func enterCall(
        _ stack: inout OperandStack, frame: Int32, nesting: Int32, at site: Int
    ) throws(VMError) -> Int {
        let target = stack[below: 0]
        memory.writeInt32(program.codeOffsets[site &+ 1], at: frame)
        if target < 0 {
            stack[below: 0] = try systemCall(target, programStack: frame, site: Int32(site), nesting: nesting)
            return site &+ 1
        }
        stack.top &-= 1
        return try jumpTarget(target, at: site)
    }
}

/// A type that does something before every instruction, or nothing.
///
/// The interpreter's loop is compiled once for each, so that the one for play pays nothing for the other.
private protocol InstructionMeter {
    /// Notes that an instruction is about to run.
    ///
    /// - Parameters:
    ///   - instruction: The instruction's number.
    ///   - machine: The machine that runs it.
    /// - Throws: ``VMError`` when the machine's budget is used up.
    static func count(_ instruction: Int, in machine: inout VirtualMachine) throws(VMError)
}

/// The meter for play, which does nothing.
///
/// It has no cases because it is never instantiated.
private enum Unmetered: InstructionMeter {
    /// Does nothing.
    ///
    /// - Parameters:
    ///   - instruction: The instruction's number.
    ///   - machine: The machine that runs it.
    @inline(__always)
    static func count(_ instruction: Int, in machine: inout VirtualMachine) {}
}

/// The meter that keeps the budget and the profile.
///
/// It has no cases because it is never instantiated.
private enum Metered: InstructionMeter {
    /// Takes one from the budget and counts the instruction in the profile, whichever the machine has.
    ///
    /// A budget that runs out faults once and is then taken away, so that the module can still be shut down.
    ///
    /// - Parameters:
    ///   - instruction: The instruction's number.
    ///   - machine: The machine that runs it.
    /// - Throws: ``VMError`` when nothing is left of the budget.
    static func count(_ instruction: Int, in machine: inout VirtualMachine) throws(VMError) {
        if let budget = machine.instructionBudget {
            guard budget > 0 else {
                machine.instructionBudget = nil
                throw machine.fault(.budgetExhausted, at: Int32(instruction))
            }
            machine.instructionBudget = budget - 1
        }
        machine.instructionCounts?[instruction] += 1
    }
}
