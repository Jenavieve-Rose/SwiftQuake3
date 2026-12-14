// SPDX-License-Identifier: GPL-2.0-or-later

/// How many instructions each procedure of a module ran (`VM_VmProfile_f`, `vm.c`).
///
/// ``VirtualMachine/startProfiling()`` begins to count and ``VirtualMachine/takeProfile(symbols:)`` gives one.
///
/// ```swift
/// machine.startProfiling()
/// try machine.call(8, arguments: [time])
/// print(machine.takeProfile()?.text ?? "")
/// ```
public struct VMProfile: Equatable, Sendable {
    /// A procedure and its share.
    public struct Entry: Equatable, Sendable {
        /// The procedure's name.
        public let name: String

        /// The number of its instructions that ran, without those of what it called.
        public let count: Int
    }

    /// The procedures, those that ran the least first, as id lists them.
    public let entries: [Entry]

    /// The number of instructions that ran.
    public var total: Int { entries.reduce(0) { $0 + $1.count } }

    /// The table that the console command `vmprofile` prints, with the total at its end.
    ///
    /// - Complexity: O(*n*), where *n* is the number of procedures.
    public var text: String {
        let total = total
        let lines = entries.map { entry in
            let percentage = total == 0 ? 0 : Int(100 * Double(Float(entry.count)) / Double(total))
            return "\(Self.padded(percentage, to: 2))% \(Self.padded(entry.count, to: 9)) \(entry.name)\n"
        }
        return lines.joined() + "    \(Self.padded(total, to: 9)) total\n"
    }

    /// Returns a number with spaces in front (`%9i`).
    ///
    /// - Parameters:
    ///   - number: The number.
    ///   - width: The least number of characters.
    /// - Returns: The text.
    private static func padded(_ number: Int, to width: Int) -> String {
        let digits = String(number)
        return String(repeating: " ", count: max(0, width - digits.count)) + digits
    }
}

/// What the console command `vminfo` says about a machine.
///
/// ```swift
/// print(machine.summary.text)
/// // ui : interpreted
/// //     code length :  244976
/// ```
public struct VMSummary: Equatable, Sendable {
    /// The module's name.
    public let name: String

    /// A Boolean value that indicates whether it runs as Swift, not in the interpreter.
    public let isTranslated: Bool

    /// The size of the bytecode in bytes.
    public let codeSize: Int

    /// The number of instructions.
    public let instructionCount: Int

    /// The size of the memory in bytes.
    public let memorySize: Int

    /// The lines that the command prints. id's table of jump targets has four bytes for each instruction.
    public var text: String {
        """
        \(name) : \(isTranslated ? "translated" : "interpreted")
            code length : \(Self.padded(codeSize))
            table length: \(Self.padded(instructionCount * 4))
            data length : \(Self.padded(memorySize))

        """
    }

    /// Returns a number with spaces in front (`%7i`).
    ///
    /// - Parameter number: The number.
    /// - Returns: At least seven characters.
    private static func padded(_ number: Int) -> String {
        let digits = String(number)
        return String(repeating: " ", count: max(0, 7 - digits.count)) + digits
    }
}

extension VirtualMachine {
    /// The machine's sizes and how it runs.
    public var summary: VMSummary {
        VMSummary(
            name: name, isTranslated: isTranslated, codeSize: program.segments.code,
            instructionCount: program.instructionCount, memorySize: memory.size)
    }

    /// Begins to count instructions, from zero.
    ///
    /// The module is interpreted from now on, and slower, until ``takeProfile(symbols:)``.
    ///
    /// ```swift
    /// machine.startProfiling()
    /// ```
    public mutating func startProfiling() {
        instructionCounts = Array(repeating: 0, count: program.instructionCount + 1)
    }

    /// Ends the count and returns it by procedure.
    ///
    /// - Parameter symbols: The names of the procedures. Leave it out to call them by number.
    /// - Returns: The profile, or `nil` when nothing was counted.
    public mutating func takeProfile(symbols: QVMSymbols = QVMSymbols()) -> VMProfile? {
        guard let counts = instructionCounts else { return nil }
        instructionCounts = nil
        let starts = program.procedures
        let entries = starts.enumerated().map { position, start in
            let end = position + 1 < starts.count ? starts[position + 1] : program.instructionCount
            return VMProfile.Entry(name: symbols.name(at: start), count: counts[start..<end].reduce(0, +))
        }
        return VMProfile(entries: entries.sorted { $0.count < $1.count })
    }
}
