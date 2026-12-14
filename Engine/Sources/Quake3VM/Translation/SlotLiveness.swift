// SPDX-License-Identifier: GPL-2.0-or-later

/// Which slots of the operand stack a block hands on to the next.
///
/// A slot needs a variable only if a block sets it and another reads it, which is so for the result of `?:` and
/// the like. Every other operand is a constant inside its block. Slot 1 is the first.
///
/// ```swift
/// let liveness = SlotLiveness(of: analysis, in: program)
/// liveness.atEnd[0]  // [1] when the first block leaves a value for the next
/// ```
struct SlotLiveness: Sendable {
    /// The slots that each block reads, or hands on, as it finds them.
    private(set) var atStart: [Set<Int>]

    /// The slots that some block reads after each block.
    private(set) var atEnd: [Set<Int>]

    /// Finds the slots.
    ///
    /// - Parameters:
    ///   - analysis: The procedure's structure.
    ///   - program: The program.
    init(of analysis: ProcedureAnalysis, in program: QVMProgram) {
        let effects = analysis.blocks.map { Self.effects(of: $0, of: analysis, in: program) }
        atStart = effects.map(\.read)
        atEnd = Array(repeating: [], count: effects.count)
        var isChanging = true
        while isChanging {
            isChanging = false
            for index in effects.indices.reversed() {
                let end = analysis.blocks[index].successors.reduce(into: Set<Int>()) { $0.formUnion(atStart[$1]) }
                guard end != atEnd[index] else { continue }
                atEnd[index] = end
                atStart[index].formUnion(end.subtracting(effects[index].written))
                isChanging = true
            }
        }
    }

    /// Returns the slots that a block reads before it sets them, and those that it sets.
    ///
    /// - Parameters:
    ///   - block: The block.
    ///   - analysis: The procedure's structure.
    ///   - program: The program.
    /// - Returns: Both sets.
    private static func effects(
        of block: BasicBlock, of analysis: ProcedureAnalysis, in program: QVMProgram
    ) -> (read: Set<Int>, written: Set<Int>) {
        var depth = block.depth
        var read: Set<Int> = []
        var written: Set<Int> = []
        for index in block.range {
            let role = program.instructions[index].opcode.role
            // Taking a value away doesn't read it, and uncovering one doesn't set it. A jump through a table can hand
            // over to the interpreter, which gets every operand.
            let isHandover = role == .jump && analysis.constantTarget(of: index) == nil
            let lowest = isHandover ? 1 : depth - role.operandCount + 1
            for slot in lowest..<(depth + 1) where role != .pop && !written.contains(slot) { read.insert(slot) }
            depth += role.resultCount - role.operandCount
            if role.resultCount == 1, role != .push { written.insert(depth) }
        }
        return (read, written)
    }
}
