// SPDX-License-Identifier: GPL-2.0-or-later

/// A run of instructions that is entered at its first and left at its last.
struct BasicBlock: Equatable, Sendable {
    /// The numbers of its instructions.
    let range: Range<Int>

    /// The number of values on the operand stack when it begins.
    let depth: Int

    /// The blocks that can run next, by their position in the procedure.
    let successors: [Int]
}

/// The structure of a procedure: its blocks, and how many operands there are at every instruction.
///
/// id's compiler never lets two ways to an instruction bring different numbers of operands, so each operand can be a
/// local variable. The analysis proves it for each procedure, and there is none for a procedure where it isn't so.
/// Such a procedure is left to the interpreter.
///
/// The targets of a jump through a table are not in the code. Any word of the data or the literals that is an instruction
/// of the procedure counts as a possible target. If the program jumps anywhere else, the interpreter takes over.
///
/// ```swift
/// ProcedureAnalysis(of: 0..<12, in: program, tableTargets: [])?.blocks.count
/// ```
struct ProcedureAnalysis: Sendable {
    /// The numbers of the procedure's instructions, from its `ENTER` to the next one.
    let range: Range<Int>

    /// The size of its frame in bytes.
    let frameSize: Int32

    /// The most operands it has at once.
    private(set) var maximumDepth = 0

    /// The blocks that can run, in the order of their instructions.
    private(set) var blocks: [BasicBlock] = []

    /// The possible targets of jumps whose target isn't a constant, in order.
    private(set) var dynamicTargets: [Int] = []

    /// The instructions of the program.
    private let instructions: [QVMInstruction]

    /// The number of operands before each instruction, by its distance from the first, or `nil` for one that can't
    /// run.
    private var depths: [Int?]

    /// The instructions that a branch or a jump names.
    private let namedTargets: Set<Int>

    /// The number of operands after each jump whose target isn't a constant.
    private var dynamicDepths: Set<Int> = []

    /// Analyses a procedure, or gives `nil` for one that only the interpreter can run.
    ///
    /// - Parameters:
    ///   - range: The numbers of its instructions, the first of which is `ENTER`.
    ///   - program: The program.
    ///   - tableTargets: The words of the program's initial memory that are numbers of instructions, in order.
    init?(of range: Range<Int>, in program: QVMProgram, tableTargets: [Int]) {
        self.range = range
        instructions = program.instructions
        frameSize = instructions[range.lowerBound].operand
        depths = Array(repeating: nil, count: range.count)
        var named: Set<Int> = []
        for index in range {
            if instructions[index].opcode.isBranch { named.insert(Int(instructions[index].operand)) }
            if instructions[index].opcode == .jump, instructions[index - 1].opcode == .constant {
                named.insert(Int(instructions[index - 1].operand))
            }
        }
        namedTargets = named
        guard follow(from: range.lowerBound, depth: 0) else { return nil }
        for target in tableTargets where !dynamicDepths.isEmpty && range.dropFirst().contains(target) {
            if constantTarget(of: target) == nil, followTable(to: target) { dynamicTargets.append(target) }
        }
        makeBlocks()
    }

    /// Takes a word of the data for the target of a jump, if the procedure still makes sense with it.
    ///
    /// A word can look like a target and be something else. Then the numbers of operands often disagree.
    ///
    /// - Parameter target: The number of an instruction.
    /// - Returns: `false`, with nothing changed, if it can't be a target; otherwise, `true`.
    private mutating func followTable(to target: Int) -> Bool {
        let saved = (depths, maximumDepth, dynamicDepths)
        for depth in dynamicDepths.sorted() {
            if follow(from: target, depth: depth) { return true }
            (depths, maximumDepth, dynamicDepths) = saved
        }
        return false
    }

    /// Returns the number of operands before an instruction.
    ///
    /// - Parameter instruction: The instruction's number.
    /// - Returns: The number, or `nil` for an instruction that can't run.
    func depth(at instruction: Int) -> Int? { depths[instruction - range.lowerBound] }

    /// Returns the position of the block that begins with an instruction.
    ///
    /// - Parameter instruction: The instruction's number.
    /// - Returns: The position in ``blocks``, or `nil` when no block begins there.
    /// - Complexity: O(log *n*), where *n* is the number of blocks.
    func block(at instruction: Int) -> Int? {
        var (low, high) = (0, blocks.count)
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].range.lowerBound < instruction { low = middle + 1 } else { high = middle }
        }
        return low < blocks.count && blocks[low].range.lowerBound == instruction ? low : nil
    }

    /// Returns where a jump goes when the instruction before it is the target.
    ///
    /// - Parameter instruction: The number of an instruction.
    /// - Returns: The target, or `nil` for another instruction, or for a jump that something else leads to.
    func constantTarget(of instruction: Int) -> Int? {
        guard instructions[instruction].opcode == .jump, instructions[instruction - 1].opcode == .constant,
            !namedTargets.contains(instruction)
        else { return nil }
        return Int(instructions[instruction - 1].operand)
    }

    /// Finds the number of operands at an instruction and at all that can run after it.
    ///
    /// - Parameters:
    ///   - start: The instruction's number.
    ///   - depth: The number of operands before it.
    /// - Returns: `false` when two ways disagree, or an instruction lacks operands or leaves the procedure.
    private mutating func follow(from start: Int, depth: Int) -> Bool {
        var waiting = [(start, depth)]
        while let (index, depth) = waiting.popLast() {
            guard range.contains(index) else { return false }
            if let known = self.depth(at: index) {
                guard known == depth else { return false }
                continue
            }
            let role = instructions[index].opcode.role
            guard depth >= role.operandCount, isAllowed(role, at: index, depth: depth) else { return false }
            depths[index - range.lowerBound] = depth
            let after = depth - role.operandCount + role.resultCount
            maximumDepth = max(maximumDepth, after)
            if role == .jump, constantTarget(of: index) == nil { dynamicDepths.insert(after) }
            for next in successors(of: index) {
                guard next > range.lowerBound else { return false }
                waiting.append((next, after))
            }
        }
        return true
    }

    /// Returns whether an instruction does what id's compiler has it do.
    ///
    /// - Parameters:
    ///   - role: What it does.
    ///   - index: Its number.
    ///   - depth: The number of operands before it.
    /// - Returns: `false` for a return that doesn't fit the procedure's beginning, or a `PUSH` that uncovers a slot
    ///   other than the first. Only the first has a known value.
    private func isAllowed(_ role: OpcodeRole, at index: Int, depth: Int) -> Bool {
        switch role {
        case .leave: depth == 1 && instructions[index].operand == frameSize
        case .push: depth == 0
        case .noOperation, .enter, .call, .pop, .constant, .localAddress, .jump, .branch, .load, .store, .argument,
            .blockCopy, .unary, .binary, .division:
            true
        }
    }

    /// Returns the instructions that can run after another, without the targets of a table.
    ///
    /// - Parameter index: The instruction's number.
    /// - Returns: The numbers, the next instruction's first.
    private func successors(of index: Int) -> [Int] {
        switch instructions[index].opcode.role {
        case .leave: []
        case .jump: constantTarget(of: index).map { [$0] } ?? []
        case .branch: [index + 1, Int(instructions[index].operand)]
        case .noOperation, .enter, .call, .push, .pop, .constant, .localAddress, .load, .store, .argument, .blockCopy,
            .unary, .binary, .division:
            [index + 1]
        }
    }

    /// Divides the instructions that can run into blocks.
    private mutating func makeBlocks() {
        var starts: Set<Int> = [range.lowerBound]
        starts.formUnion(dynamicTargets)
        for index in range where depth(at: index) != nil {
            let next = successors(of: index)
            if next != [index + 1] { starts.formUnion(next) }
        }
        let ordered = starts.sorted()
        let positions = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1, $0) })
        blocks = ordered.map { start in
            var last = start
            while successors(of: last) == [last + 1], !starts.contains(last + 1) { last += 1 }
            var next = successors(of: last)
            if instructions[last].opcode == .jump, constantTarget(of: last) == nil { next = dynamicTargets }
            let depth = depth(at: start) ?? 0
            return BasicBlock(range: start..<(last + 1), depth: depth, successors: next.compactMap { positions[$0] })
        }
    }
}
