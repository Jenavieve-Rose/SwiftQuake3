// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The names of a program's procedures (`VM_LoadSymbols`, `vm.c`).
///
/// id's assembler writes them beside the program, as `vm/<name>.map`. The retail game has no such files, so a
/// procedure without a name is called by its number.
///
/// ```swift
/// let symbols = QVMSymbols(text: "0 0 vmMain\n0 22 G_InitGame\n")
/// symbols.name(at: 0x22)  // "G_InitGame"
/// ```
public struct QVMSymbols: Equatable, Sendable {
    /// The names by the number of the procedure's first instruction.
    private var names: [Int: String] = [:]

    /// Creates an empty table, in which every procedure goes by its number.
    public init() {}

    /// Creates a table from a `.map` file.
    ///
    /// - Parameter text: A line for each symbol: its segment and its value, both in hexadecimal digits, and its
    ///   name. Only segment 0, the code, counts. Anything else is left out.
    public init(text: String) {
        for line in text.gameBytes.split(separator: UInt8(ascii: "\n")) {
            let fields = line.split { $0.isGameWhitespace }.map { String(gameBytes: $0) }
            guard fields.count >= 3, Int(fields[0], radix: 16) == 0, let value = Int(fields[1], radix: 16) else {
                continue
            }
            names[value] = fields[2]
        }
    }

    /// Returns the name of a procedure.
    ///
    /// - Parameter instruction: The number of its first instruction.
    /// - Returns: The name, or `procedure` and the number.
    public func name(at instruction: Int) -> String { names[instruction] ?? "procedure \(instruction)" }
}

extension QVMProgram {
    /// The numbers of the instructions that begin a procedure, in order.
    ///
    /// - Complexity: O(*n*), where *n* is the number of instructions.
    public var procedures: [Int] {
        (0..<instructionCount).filter { instructions[$0].opcode == .enter }
    }

    /// Returns a procedure as text, an instruction to a line.
    ///
    /// ```swift
    /// print(program.listing(of: 0, symbols: QVMSymbols()))
    /// // procedure 0:
    /// //        0  ENTER 28
    /// ```
    ///
    /// - Parameters:
    ///   - procedure: The number of its first instruction.
    ///   - symbols: The names of the procedures, for its first line and for what it calls.
    /// - Returns: The lines, each with a line break.
    public func listing(of procedure: Int, symbols: QVMSymbols) -> String {
        var text = symbols.name(at: procedure) + ":\n"
        var index = procedure
        repeat {
            let number = String(index)
            text += String(repeating: " ", count: max(0, 8 - number.count)) + number + "  \(instructions[index])"
            if instructions[index].opcode == .constant, instructions[index + 1].opcode == .call {
                let target = instructions[index].operand
                text += target < 0 ? "  ; system call \(~target)" : "  ; \(symbols.name(at: Int(target)))"
            }
            text += "\n"
            index += 1
        } while index < instructionCount && instructions[index].opcode != .enter
        return text
    }
}
