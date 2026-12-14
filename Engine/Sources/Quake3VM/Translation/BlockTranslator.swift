// SPDX-License-Identifier: GPL-2.0-or-later

/// Turns the instructions of one block into Swift statements.
///
/// It runs the block on values that it knows only by name. An instruction that sets a value becomes a constant,
/// which is left out if nothing uses it. One that reads or writes memory, calls or can fail keeps its place.
struct BlockTranslator {
    /// The procedure's structure.
    let analysis: ProcedureAnalysis

    /// The program.
    let program: QVMProgram

    /// The numbers of the instructions that begin a procedure.
    let procedures: Set<Int>

    /// What each slot of the operand stack holds.
    ///
    /// Those above ``depth`` keep what was taken from them.
    private var slots: [TranslatedValue]

    /// The number of operands.
    private var depth: Int

    /// The statements so far.
    private(set) var steps: [TranslatedStep] = []

    /// The last statements, which leave the block.
    private(set) var exit: [String] = []

    /// The values that ``exit`` uses.
    private(set) var exitOperands: [TranslatedValue] = []

    /// Translates a block.
    ///
    /// - Parameters:
    ///   - position: The block's position in the procedure.
    ///   - analysis: The procedure's structure.
    ///   - program: The program.
    ///   - procedures: The numbers of the instructions that begin a procedure.
    init(_ position: Int, of analysis: ProcedureAnalysis, in program: QVMProgram, procedures: Set<Int>) {
        self.analysis = analysis
        self.program = program
        self.procedures = procedures
        let block = analysis.blocks[position]
        slots = (0...max(analysis.maximumDepth, 1)).map { .slot($0) }
        // The call took the procedure's own number from the first slot, and left it there.
        if position == 0 { slots[1] = .constant(Int32(analysis.range.lowerBound)) }
        depth = block.depth
        for index in block.range { translate(program.instructions[index], at: index) }
        if exit.isEmpty { exit = ["fallthrough"] }
    }

    /// Returns what a slot holds at the end of the block.
    ///
    /// - Parameter slot: The slot.
    /// - Returns: The value.
    func value(ofSlot slot: Int) -> TranslatedValue { slots[slot] }

    /// Translates an instruction.
    ///
    /// - Parameters:
    ///   - instruction: The instruction.
    ///   - index: Its number.
    private mutating func translate(_ instruction: QVMInstruction, at index: Int) {
        let operand = instruction.operand
        switch instruction.opcode.role {
        case .noOperation, .enter: break
        case .leave:
            let result = pop()
            leave("return try machine.leave(with: \(result.text), at: \(index), frame: sp, call)", using: [result])
        case .call: call(at: index)
        case .push: depth += 1
        case .pop: depth -= 1
        case .constant: push(.constant(operand))
        case .localAddress: push(.frameAddress(operand))
        case .jump: jump(at: index)
        case .branch(let function): branch(function, to: Int(operand))
        case .load(let function):
            let address = pop()
            push(step("machine.memory.\(function)(at: \(address.text))", using: [address], isPure: true))
        case .store(let function):
            let (address, value) = popTwo()
            perform("machine.memory.\(function)(\(value.text), at: \(address.text))", using: [address, value])
        case .argument:
            let value = pop()
            let place = TranslatedValue.frameAddress(operand)
            perform("machine.memory.writeInt32(\(value.text), at: \(place.text))", using: [value])
        case .blockCopy: copyBlock(operand, at: index)
        case .unary(let function):
            let value = pop()
            push(step("VMArithmetic.\(function)(\(value.text))", using: [value], isPure: true))
        case .binary(let function): combine(function)
        case .division(let function): divide(function, at: index)
        }
    }

    /// Translates a comparison, which ends the block.
    ///
    /// - Parameters:
    ///   - function: The name of a function of ``VMArithmetic``.
    ///   - target: The number of the instruction to go on at if it is true.
    private mutating func branch(_ function: String, to target: Int) {
        let (first, second) = popTwo()
        let condition = "VMArithmetic.\(function)(\(first.text), \(second.text))"
        leave(
            "if \(condition) {", "    \(goto(target))", "    continue", "}", "fallthrough",
            using: [first, second])
    }

    /// Translates `BLOCK_COPY`.
    ///
    /// - Parameters:
    ///   - count: The size in bytes.
    ///   - index: The instruction's number.
    private mutating func copyBlock(_ count: Int32, at index: Int) {
        let (destination, source) = popTwo()
        let copy = "machine.memory.copyBlock(\(count), from: \(source.text), to: \(destination.text))"
        perform(
            "guard \(copy) else { throw machine.fault(.misalignedBlockCopy, at: \(index)) }",
            using: [destination, source])
    }

    /// Replaces two operands by a division, after a check of the second unless it is a number other than zero.
    ///
    /// - Parameters:
    ///   - function: The name of a function of ``VMArithmetic``.
    ///   - index: The instruction's number.
    private mutating func divide(_ function: String, at index: Int) {
        let divisor = slots[depth]
        if case .constant(let number) = divisor, number != 0 {
            combine(function)
            return
        }
        let check = "VMArithmetic.isNotEqual(\(divisor.text), 0)"
        perform("guard \(check) else { throw machine.fault(.divisionByZero, at: \(index)) }", using: [divisor])
        combine(function)
    }

    /// Replaces two operands by a function of them.
    ///
    /// - Parameter function: The name of a function of ``VMArithmetic``.
    private mutating func combine(_ function: String) {
        let (first, second) = popTwo()
        if function == "add", let sum = first.adding(second) {
            push(sum)
            return
        }
        let text = "VMArithmetic.\(function)(\(first.text), \(second.text))"
        push(step(text, using: [first, second], isPure: true))
    }

    /// Translates `CALL`, whose target is mostly a constant: a procedure, or a system call.
    ///
    /// - Parameter index: The instruction's number.
    private mutating func call(at index: Int) {
        let target = pop()
        let returnAddress = program.codeOffsets[index + 1]
        perform("machine.memory.writeInt32(\(returnAddress), at: sp)", using: [])
        let inner = "call.inner(frame: sp, returnAddress: \(returnAddress), depth: \(depth))"
        let text =
            switch target {
            case .constant(let number) where number < 0:
                "try machine.systemCall(\(number), programStack: sp, site: \(index), nesting: call.nesting &+ 1)"
            case .constant(let number) where procedures.contains(Int(number)): "try p\(number)(&machine, \(inner))"
            case .constant, .frameAddress, .slot, .step:
                "try callTarget(\(target.text), in: &machine, \(inner), site: \(index))"
            }
        push(step(text, using: [target], isPure: false))
    }

    /// Translates `JUMP`, to a constant or through a table.
    ///
    /// - Parameter index: The instruction's number.
    private mutating func jump(at index: Int) {
        let target = pop()
        if let constant = analysis.constantTarget(of: index) {
            leave(goto(constant), "continue", using: [])
            return
        }
        let operands = (0..<depth).map { slots[$0 + 1] }
        let rest = "operands: [\(operands.map(\.text).joined(separator: ", "))], call"
        let elsewhere = "return try machine.jump(to: \(target.text), at: \(index), frame: sp, \(rest))"
        let targets = analysis.dynamicTargets.filter { analysis.depth(at: $0) == depth }
        guard !targets.isEmpty else {
            leave(elsewhere, using: [target] + operands)
            return
        }
        let cases = targets.map { "case \($0): \(goto($0))" }
        exit = ["switch \(target.text) {"] + cases + ["default: \(elsewhere)", "}", "continue"]
        exitOperands = [target] + operands
    }

    /// Returns the statement that makes a block the next.
    ///
    /// - Parameter instruction: The number of the block's first instruction.
    /// - Returns: The statement.
    private func goto(_ instruction: Int) -> String { "block = \(analysis.block(at: instruction) ?? -1)" }

    /// Sets the statements that leave the block.
    ///
    /// - Parameters:
    ///   - lines: The statements.
    ///   - operands: The values that they use.
    private mutating func leave(_ lines: String..., using operands: [TranslatedValue]) {
        exit = lines
        exitOperands = operands
    }

    /// Adds a statement that does something.
    ///
    /// - Parameters:
    ///   - text: The statement.
    ///   - operands: The values that it uses.
    private mutating func perform(_ text: String, using operands: [TranslatedValue]) {
        steps.append(TranslatedStep(result: nil, operands: operands, text: text, isPure: false))
    }

    /// Adds a statement that sets a value.
    ///
    /// - Parameters:
    ///   - text: The expression.
    ///   - operands: The values that it uses.
    ///   - isPure: Whether it can be left out when nothing uses the value.
    /// - Returns: The value.
    private mutating func step(
        _ text: String, using operands: [TranslatedValue], isPure: Bool
    ) -> TranslatedValue {
        steps.append(TranslatedStep(result: steps.count, operands: operands, text: text, isPure: isPure))
        return .step(steps.count - 1)
    }

    /// Puts a value on the operand stack.
    ///
    /// - Parameter value: The value.
    private mutating func push(_ value: TranslatedValue) {
        depth += 1
        slots[depth] = value
    }

    /// Takes the topmost value.
    ///
    /// - Returns: The value.
    private mutating func pop() -> TranslatedValue {
        depth -= 1
        return slots[depth + 1]
    }

    /// Takes the two topmost values.
    ///
    /// - Returns: The lower one, then the topmost.
    private mutating func popTwo() -> (TranslatedValue, TranslatedValue) {
        depth -= 2
        return (slots[depth + 1], slots[depth + 2])
    }
}
