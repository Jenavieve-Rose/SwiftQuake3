// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of the Swift that the translator writes (chunk 5.7).
///
/// What it does when it runs is in
/// ``TranslatedModuleTests``.
@Suite("QVM translator")
struct QVMTranslatorTests {
    /// Returns all the text for a program.
    ///
    /// - Parameter assembler: The program.
    /// - Returns: The files' text in order.
    /// - Throws: The decoder's error.
    private static func text(_ assembler: QVMAssembler) throws -> String {
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        return QVMTranslator(program: program, name: "test").files.map(\.contents).joined()
    }

    @Test("The same program gives the same files, in pieces of some procedures each")
    func deterministic() throws {
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "sequences"), file: "")
        let files = QVMTranslator(program: program, name: "sequences").files
        #expect(files == QVMTranslator(program: program, name: "sequences").files)
        #expect(files.count > 100)
        #expect(files[0].name == "QVM_sequences_\(program.checksum.prefix(8)).swift")
        #expect(files[0].contents.contains("\"\(program.checksum)\""))
        #expect(Set(files.map(\.name)).count == files.count)
    }

    @Test("A choice between two values becomes a variable, and everything else a constant")
    func choice() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(9, 16)
        assembler.add(29)
        assembler.add(8, 0)
        assembler.add(11, "other")
        assembler.add(8, 5)
        assembler.add(8, "end")
        assembler.add(10)
        assembler.label("other")
        assembler.add(8, 6)
        assembler.label("end")
        assembler.add(4, 8)
        let text = try Self.text(assembler)
        #expect(text.contains("let t0 = machine.memory.readInt32(at: sp &+ 16)"))
        #expect(text.contains("if VMArithmetic.isEqual(t0, 0) {"))
        #expect(text.contains("s1 = 5") && text.contains("s1 = 6"))
        #expect(text.contains("let v1 = s1"))
        #expect(text.contains("return try machine.leave(with: v1, at: 9, frame: sp, call)"))
    }

    @Test("A jump to a place that no table names hands over with every operand")
    func handover() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(9, 16)
        assembler.add(29)
        assembler.add(8, 0)
        assembler.add(8, 0)
        assembler.add(11, "jump")
        assembler.add(1)
        assembler.label("jump")
        assembler.add(9, 20)
        assembler.add(29)
        assembler.add(10)
        let text = try Self.text(assembler)
        #expect(text.contains("s1 = t0"))
        #expect(text.contains("operands: [v1], call)"))
    }

    @Test("A jump by a table in the data goes to its places without the interpreter")
    func jumpTable() throws {
        var assembler = QVMAssembler()
        assembler.data = [0, "one", "two"]
        assembler.add(3, 8)
        assembler.add(9, 16)
        assembler.add(29)
        assembler.add(10)
        for (name, value) in [("one", Int32(1)), ("two", 2)] {
            assembler.label(name)
            assembler.add(8, .number(value))
            assembler.add(4, 8)
        }
        let text = try Self.text(assembler)
        #expect(text.contains("switch t0 {"))
        #expect(text.contains("case 4: block = ") && text.contains("case 6: block = "))
    }

    @Test("A block that leaves the operands as they are doesn't set them")
    func untouchedOperands() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(8, 1)
        assembler.add(8, 2)
        assembler.add(9, 16)
        assembler.add(29)
        assembler.add(8, 0)
        assembler.add(11, "sum")
        assembler.add(1)
        assembler.label("sum")
        assembler.add(38)
        assembler.add(4, 8)
        let text = try Self.text(assembler)
        #expect(text.contains("s1 = 1") && text.contains("s2 = 2"))
        // Swift refuses a variable that is set to itself.
        #expect(!text.contains("s1 = s1") && !text.contains("s2 = s2"))
        #expect(!text.contains("s1 = v1") && !text.contains("s2 = v2"))
    }

    @Test("A system call goes to the bridge, and a procedure is called by name")
    func calls() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(8, -3)
        assembler.add(5)
        assembler.add(7)
        assembler.add(8, "second")
        assembler.add(5)
        assembler.add(4, 8)
        assembler.label("second")
        assembler.add(3, 8)
        assembler.add(8, 1)
        assembler.add(4, 8)
        let text = try Self.text(assembler)
        #expect(text.contains("_ = try machine.systemCall(-3, programStack: sp, site: 2, nesting: call.nesting &+ 1)"))
        #expect(text.contains("let t3 = try p7(&machine, call.inner("))
    }

    @Test("A procedure that makes no sense is left to the interpreter")
    func malformed() throws {
        // A return of another size, a value missing, two ways with different depths, no return at all,
        // and a push that uncovers an older value.
        let bodies: [[(UInt8, QVMAssembler.Operand?)]] = [
            [(8, 1), (4, 12)], [(38, nil), (4, 8)], [(8, 1), (8, 0), (8, 0), (11, 1), (4, 8)], [(8, 1)],
            [(8, 1), (6, nil), (7, nil), (4, 8)],
        ]
        for body in bodies {
            var assembler = QVMAssembler()
            assembler.add(3, 8)
            for (opcode, operand) in body { assembler.add(opcode, operand) }
            let text = try Self.text(assembler)
            #expect(text.contains("        try machine.interpret(0, call)\n"), "\(body)")
        }
    }

    @Test("The list names every translated type")
    func index() {
        let index = QVMTranslator.index(of: ["QVM_a", "QVM_b"], in: "TranslatedModules")
        #expect(index.name == "Index.swift")
        #expect(index.contents.contains("extension TranslatedModules {"))
        #expect(index.contents.contains("        QVM_a.self,\n        QVM_b.self,\n"))
    }
}
