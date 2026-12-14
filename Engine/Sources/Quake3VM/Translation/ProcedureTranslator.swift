// SPDX-License-Identifier: GPL-2.0-or-later

/// Writes one procedure of a program as a Swift function.
///
/// The function does what ``VirtualMachine`` would: the same reads and writes of the memory in the same order, the
/// same calls, the same faults at the same instructions. A procedure with one block has no loop. In any other, a
/// `switch` in a loop runs the block that the last one named.
struct ProcedureTranslator {
    /// The procedure's structure.
    private let analysis: ProcedureAnalysis

    /// The slots that blocks hand on to each other.
    private let liveness: SlotLiveness

    /// The blocks as statements.
    private let blocks: [BlockTranslator]

    /// Translates a procedure.
    ///
    /// - Parameters:
    ///   - analysis: The procedure's structure.
    ///   - program: The program.
    ///   - procedures: The numbers of the instructions that begin a procedure.
    init(_ analysis: ProcedureAnalysis, in program: QVMProgram, procedures: Set<Int>) {
        self.analysis = analysis
        liveness = SlotLiveness(of: analysis, in: program)
        blocks = analysis.blocks.indices.map {
            BlockTranslator($0, of: analysis, in: program, procedures: procedures)
        }
    }

    /// The lines of the function.
    ///
    /// - Complexity: O(*n*), where *n* is the number of instructions.
    var lines: [String] {
        let start = analysis.range.lowerBound
        let bodies = blocks.indices.map { body(of: $0) }
        var lines = [
            "static func p\(start)(_ machine: inout VirtualMachine, _ call: TranslatedCall) throws(VMError) -> Int32 {",
            "    let sp = call.programStack &- \(analysis.frameSize)",
            "    guard machine.hasRoom(frame: sp, operands: \(analysis.maximumDepth), call) else {",
            "        return try machine.interpret(\(start), call)", "    }",
        ]
        guard blocks.count > 1 || !analysis.blocks[0].successors.isEmpty else {
            return lines + bodies[0].lines.map { "    " + $0 } + ["}"]
        }
        let written = bodies.reduce(into: Set<Int>()) { $0.formUnion($1.written) }
        let read = bodies.reduce(into: Set<Int>()) { $0.formUnion($1.read) }
        for slot in written.union(read).sorted() {
            lines.append("    \(written.contains(slot) ? "var" : "let") s\(slot): Int32 = 0")
            if !read.contains(slot) { lines.append("    _ = s\(slot)") }
        }
        lines += ["    var block = 0", "    while true {", "        switch block {"]
        for (position, body) in bodies.enumerated() {
            lines.append("        case \(position):")
            lines += body.lines.map { "            " + $0 }
        }
        return lines + [
            "        default: throw machine.fault(.invalidJump(Int32(block)), at: \(start))", "        }", "    }", "}",
        ]
    }

    /// Returns the statements of a block, without those that nothing needs.
    ///
    /// - Parameter position: The block's position.
    /// - Returns: The statements, and the slots that they read and set.
    private func body(of position: Int) -> (lines: [String], read: Set<Int>, written: Set<Int>) {
        let block = blocks[position]
        let results = liveness.atEnd[position].sorted().compactMap { slot in
            let value = block.value(ofSlot: slot)
            return value == .slot(slot) ? nil : (slot: slot, value: value)
        }
        var needed = Set(block.exitOperands).union(results.map(\.value))
        var lines: [String] = []
        for step in block.steps.reversed() {
            let isUsed = step.result.map { needed.contains(.step($0)) } ?? false
            guard isUsed || !step.isPure else { continue }
            needed.formUnion(step.operands)
            guard let result = step.result else {
                lines.append(step.text)
                continue
            }
            lines.append((isUsed ? "let t\(result) = " : "_ = ") + step.text)
        }
        let read = Set(
            needed.compactMap { value in
                if case .slot(let slot) = value { return slot }
                return nil
            })
        lines = read.sorted().map { "let v\($0) = s\($0)" } + lines.reversed()
        lines += results.map { "s\($0.slot) = \($0.value.text)" } + block.exit
        return (lines, read, Set(results.map(\.slot)))
    }
}
