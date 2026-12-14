// SPDX-License-Identifier: GPL-2.0-or-later

/// Writes a program as Swift, before the engine is built (design decision D-16).
///
/// `q3tool vm translate` runs it. Nothing is translated while the game runs. Each procedure becomes a function of
/// one type that conforms to ``TranslatedModule``, and the functions are spread over files, because the compiler
/// works on files in parallel. The same program always gives the same text.
///
/// The type holds the checksum of the `.qvm` file, so ``VirtualMachine`` runs it only for that file. The text is made
/// from the game's own code, so like the game's data it must not be shared.
///
/// Procedures that id's compiler can't have made go to the interpreter. The results stay the same, unless one takes
/// operands that its caller left on the stack.
///
/// ```swift
/// for file in QVMTranslator(program: program, name: "ui").files { print(file.name) }
/// // QVM_ui_0123abcd.swift
/// // QVM_ui_0123abcd+0.swift
/// ```
public struct QVMTranslator: Sendable {
    /// A source file.
    public struct File: Equatable, Sendable {
        /// The file's name.
        public let name: String

        /// The file's text.
        public let contents: String
    }

    /// The number of instructions after which the next procedure goes to another file.
    private static let instructionsPerFile = 1000

    /// The first lines of every file.
    private static let heading = """
        // Made by q3tool from the player's own game files. Do not change, commit or share it.
        """

    /// The program.
    private let program: QVMProgram

    /// The name of the type.
    public let typeName: String

    /// Creates a translator.
    ///
    /// - Parameters:
    ///   - program: The program.
    ///   - name: The module's name, such as `ui`, which becomes a part of the type's name.
    public init(program: QVMProgram, name: String) {
        self.program = program
        typeName = "QVM_\(name)_\(program.checksum.prefix(8))"
    }

    /// Returns the file that lists translated modules, for the target that they are compiled in.
    ///
    /// - Parameters:
    ///   - typeNames: The names of their types.
    ///   - list: The name of the target's ``TranslatedModuleList``.
    /// - Returns: The file.
    public static func index(of typeNames: [String], in list: String) -> File {
        let types = typeNames.map { "        \($0).self,\n" }.joined()
        return File(
            name: "Index.swift",
            contents: heading + "\npublic import Quake3VM\n\n" + """
                extension \(list) {
                    /// The modules that were translated.
                    public static let all: [any TranslatedModule.Type] = [
                \(types)    ]
                }

                """)
    }

    /// Some procedures that share a file.
    private struct Group {
        /// The numbers of the procedures' first instructions, in order.
        var starts: [Int] = []

        /// The lines of their functions.
        var lines: [String] = []

        /// The number of their instructions.
        var instructionCount = 0
    }

    /// The files: first the type, which finds the file that has a procedure, then the procedures.
    ///
    /// - Complexity: O(*n*), where *n* is the number of instructions.
    public var files: [File] {
        let starts = program.procedures
        let numbers = Set(starts)
        let tableTargets = possibleTableTargets
        var groups = [Group()]
        for (position, start) in starts.enumerated() {
            if groups[groups.count - 1].instructionCount >= Self.instructionsPerFile { groups.append(Group()) }
            let end = position + 1 < starts.count ? starts[position + 1] : program.instructionCount
            let analysis = ProcedureAnalysis(of: start..<end, in: program, tableTargets: tableTargets)
            let lines = analysis.map { ProcedureTranslator($0, in: program, procedures: numbers).lines }
            groups[groups.count - 1].starts.append(start)
            groups[groups.count - 1].lines += [""] + (lines ?? Self.interpretedProcedure(start))
            groups[groups.count - 1].instructionCount += end - start
        }
        return [typeFile(groups)] + groups.enumerated().map { file(of: $1, number: $0) }
    }

    /// The words of the data and the literals that are numbers of instructions, in order.
    private var possibleTableTargets: [Int] {
        let data = program.initialMemory
        let words = stride(from: 0, to: data.count - 3, by: 4).map { offset in
            (0..<4).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
        }
        return Set(words.filter { $0 < program.instructionCount }).sorted()
    }

    /// Returns the lines of a procedure that only the interpreter can run.
    ///
    /// - Parameter start: The number of its first instruction.
    /// - Returns: The lines of the function, which hands over.
    private static func interpretedProcedure(_ start: Int) -> [String] {
        [
            "static func p\(start)(_ machine: inout VirtualMachine, _ call: TranslatedCall) throws(VMError) -> Int32 {",
            "    try machine.interpret(\(start), call)", "}",
        ]
    }

    /// Returns the lines of a function that calls a procedure by its number.
    ///
    /// Each file has its own. In a build without optimisation a `switch` needs room on the stack for every case, so
    /// one for the whole program could fill a thread's stack.
    ///
    /// - Parameters:
    ///   - signature: The function's name, with `public` before it if it needs that.
    ///   - cases: The cases that choose a function.
    /// - Returns: The lines.
    private static func dispatcher(_ signature: String, _ cases: [String]) -> [String] {
        [
            "\(signature)(",
            "    _ procedure: Int32, in machine: inout VirtualMachine, _ call: TranslatedCall, site: Int32",
            ") throws(VMError) -> Int32 {", "    switch procedure {",
        ] + cases.map { "    \($0)" } + [
            "    default: return try machine.interpretUnknown(procedure, call, site: site)", "    }", "}",
        ]
    }

    /// Returns a file with procedures.
    ///
    /// - Parameters:
    ///   - group: The procedures.
    ///   - number: The file's number.
    /// - Returns: The file.
    private func file(of group: Group, number: Int) -> File {
        let cases = group.starts.map { "case \($0): return try p\($0)(&machine, call)" }
        let lines = Self.dispatcher("static func group\(number)", cases) + group.lines
        return File(
            name: "\(typeName)+\(number).swift",
            contents: Self.heading + "\nimport Quake3VM\n\nextension \(typeName) {\n" + Self.indented(lines) + "}\n")
    }

    /// Returns the file with the type.
    ///
    /// - Parameter groups: The procedures of the other files.
    /// - Returns: The file.
    private func typeFile(_ groups: [Group]) -> File {
        let cases = groups.enumerated().compactMap { number, group in
            group.starts.last.map { last in
                "case \(group.starts[0])...\(last): return try group\(number)(procedure, in: &machine, call, site: site)"
            }
        }
        let lines =
            ["public static let checksum = \"\(program.checksum)\"", ""]
            + Self.dispatcher("public static func call", cases)
        return File(
            name: "\(typeName).swift",
            contents: Self.heading + """

                public import Quake3VM

                /// The program whose file has the checksum below.
                public enum \(typeName): TranslatedModule {
                \(Self.indented(lines))}

                """)
    }

    /// Returns lines as text, one step further in.
    ///
    /// - Parameter lines: The lines.
    /// - Returns: The text, with a line break after each line.
    private static func indented(_ lines: [String]) -> String {
        lines.map { $0.isEmpty ? "\n" : "    \($0)\n" }.joined()
    }
}
