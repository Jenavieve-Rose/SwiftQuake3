// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

/// The subcommand `vm`, which looks into `.qvm` files and translates them.
///
/// ```swift
/// try VMTool(arguments: ["info", "vm/ui.qvm"]).run()
/// ```
struct VMTool {
    /// How to use the subcommand.
    static let usage = """
        usage: q3tool vm info <program>...
               q3tool vm disassemble <program> [procedure]
               q3tool vm profile <program>...
               q3tool vm translate --list <type> --output <folder> <program>...
        A program is a .qvm file, or with --data <folder> a module in the game's files: ui, or missionpack/ui.
        """

    /// A program that the tool was asked about.
    struct Subject {
        /// The module's name, such as `ui`.
        let name: String

        /// The program.
        let program: QVMProgram

        /// The names of its procedures, if there is a `.map` file beside it.
        let symbols: QVMSymbols
    }

    /// The words that aren't options, the action first.
    private let words: [String]

    /// The options and their values.
    private let options: [String: String]

    /// Creates the subcommand.
    ///
    /// - Parameter arguments: What follows `vm` on the command line.
    /// - Throws: ``ToolError`` for an option that doesn't exist or has no value.
    init(arguments: [String]) throws(ToolError) {
        var words: [String] = []
        var options: [String: String] = [:]
        var rest = arguments[...]
        while let word = rest.popFirst() {
            guard word.hasPrefix("--") else {
                words.append(word)
                continue
            }
            guard ["--data", "--list", "--output"].contains(word), let value = rest.popFirst() else {
                throw ToolError("bad option \(word)\n\(Self.usage)")
            }
            options[word] = value
        }
        self.words = words
        self.options = options
    }

    /// Does what the first word says.
    ///
    /// - Throws: ``ToolError``, or the error of a file that can't be read or written.
    func run() throws {
        guard let action = words.first, words.count > 1 else { throw ToolError(Self.usage) }
        let names = Array(words.dropFirst())
        switch action {
        case "info":
            for name in names { printFacts(of: try subject(name)) }
        case "disassemble": try disassemble(try subject(names[0]), from: names.dropFirst().first)
        case "profile":
            for name in names { try VMWorkload(try subject(name)).run() }
        case "translate": try translate(try names.map { try subject($0) })
        default: throw ToolError("unknown action \(action)\n\(Self.usage)")
        }
    }

    /// Reads a program.
    ///
    /// - Parameter word: The path of a `.qvm` file. If the game's folder is given, a module's name instead, after
    ///   the name of the game that has it and a slash if that isn't `baseq3`.
    /// - Returns: The program with its name and symbols.
    /// - Throws: ``ToolError`` when there is none, or the error of a file that can't be read.
    private func subject(_ word: String) throws -> Subject {
        guard let folder = options["--data"] else {
            let file = URL(filePath: word)
            let map = file.deletingPathExtension().appendingPathExtension("map")
            let symbols = (try? Data(contentsOf: map)).map { QVMSymbols(text: String(gameBytes: $0)) }
            return Subject(
                name: file.deletingPathExtension().lastPathComponent,
                program: try QVMProgram(contents: [UInt8](try Data(contentsOf: file)), file: word),
                symbols: symbols ?? QVMSymbols())
        }
        let parts = word.split(separator: "/").map(String.init)
        guard let name = parts.last else { throw ToolError("a program has no name") }
        // Nothing is saved, so the second folder never comes to be.
        let unused = FileManager.default.temporaryDirectory.appending(path: "q3tool-\(UUID().uuidString)")
        let files = try GameFileSystem(
            folders: GameFolders(data: URL(filePath: folder), saved: unused, game: parts.count > 1 ? parts[0] : ""))
        guard let contents = try files.contents(of: "vm/\(name).qvm") else {
            throw ToolError("there is no vm/\(name).qvm in \(folder)")
        }
        let map = try files.contents(of: "vm/\(name).map")
        return Subject(
            name: name, program: try QVMProgram(contents: contents, file: "vm/\(name).qvm"),
            symbols: map.map { QVMSymbols(text: String(gameBytes: $0)) } ?? QVMSymbols())
    }

    /// Prints a program's sizes and checksum.
    ///
    /// - Parameter subject: The program.
    private func printFacts(of subject: Subject) {
        let program = subject.program
        print(
            """
            \(subject.name)
                instructions   \(program.instructionCount)
                procedures     \(program.procedures.count)
                code           \(program.segments.code) bytes
                data           \(program.segments.data) bytes
                literals       \(program.segments.literals) bytes
                uninitialised  \(program.segments.uninitialized) bytes
                memory         \(program.memorySize) bytes
                SHA-256        \(program.checksum)
            """)
    }

    /// Prints a program's instructions.
    ///
    /// - Parameters:
    ///   - subject: The program.
    ///   - procedure: The name of one procedure or the number of its first instruction, or `nil` for all.
    /// - Throws: ``ToolError`` when there is no such procedure.
    private func disassemble(_ subject: Subject, from procedure: String?) throws {
        let (program, symbols) = (subject.program, subject.symbols)
        let chosen = program.procedures.filter { start in
            procedure.map { $0 == String(start) || $0 == symbols.name(at: start) } ?? true
        }
        guard !chosen.isEmpty else { throw ToolError("no procedure \(procedure ?? "") in \(subject.name)") }
        for start in chosen { print(program.listing(of: start, symbols: symbols)) }
    }

    /// Writes programs as Swift.
    ///
    /// - Parameter subjects: The programs. One that was there before is left out.
    /// - Throws: ``ToolError`` without the two options, or the error of a file that can't be written.
    private func translate(_ subjects: [Subject]) throws {
        guard let list = options["--list"], let output = options["--output"] else { throw ToolError(Self.usage) }
        let folder = URL(filePath: output)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var names: [String] = []
        for subject in subjects {
            let translator = QVMTranslator(program: subject.program, name: subject.name)
            guard !names.contains(translator.typeName) else { continue }
            let files = translator.files
            for file in files { try Data(file.contents.utf8).write(to: folder.appending(path: file.name)) }
            names.append(translator.typeName)
            print("\(subject.name): \(subject.program.procedures.count) procedures in \(files.count) files")
        }
        let index = QVMTranslator.index(of: names, in: list)
        try Data(index.contents.utf8).write(to: folder.appending(path: index.name))
    }
}
