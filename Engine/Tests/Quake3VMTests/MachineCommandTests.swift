// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of the console's commands for virtual machines, and of profiles (chunk 5.6).
@Suite("Virtual machine commands")
struct MachineCommandTests {
    /// A console that has virtual machines.
    private struct Console: VMCommandContext {
        /// The text waiting to run.
        var commandBuffer = CommandBuffer()

        /// The commands that can run.
        var commands = CommandRegistry<Console>()

        /// The console's variables.
        var variables = ConsoleVariables()

        /// The text printed so far.
        var printed = ""

        /// The machines that `vminfo` lists.
        var machineSummaries: [VMSummary] = []

        /// The profile that `vmprofile` prints.
        var profile: VMProfile?

        /// Returns the profile.
        ///
        /// - Returns: The profile, or `nil` when the test gave none.
        func takeMachineProfile() -> VMProfile? { profile }

        /// Keeps printed text.
        ///
        /// - Parameter text: The text.
        mutating func print(_ text: String) { printed += text }

        /// Ignores text for developers.
        ///
        /// - Parameter text: The text.
        func printDeveloper(_ text: String) {}

        /// Returns no script.
        ///
        /// - Parameter path: The script's path.
        /// - Returns: `nil`.
        func readScript(at path: String) -> String? { nil }

        /// Ignores a line for the server.
        ///
        /// - Parameter arguments: The line.
        func forward(_ arguments: CommandArguments) {}
    }

    @Test("vminfo prints id's lines, and vmprofile its table")
    func commands() throws {
        let trace = try ReferenceTrace(named: "virtual-machine.txt")
        let expected = try #require(trace.steps.first { $0.verb == "vminfo" }?.rows.first?.last)
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "sequences"), file: "")
        let machine = VirtualMachine(program: program, name: "sequences", handler: ProgramHost())
        var console = Console()
        console.registerVariableCommands()
        try console.registerVMCommands()
        #expect(console.variables["vm_game"]?.value == "0")
        #expect(console.execution(of: .game) == .native)
        console.machineSummaries = [machine.summary]
        console.addCommandText("vminfo\nvmprofile\nset vm_ui 1\nset vm_cgame 0\n")
        try console.executeCommandBuffer()
        #expect(console.printed == expected)
        #expect(console.execution(of: .userInterface) == .interpreted)
        #expect(console.execution(of: .clientGame) == .native)
        console.addCommandText("set fs_game missionpack\n")
        try console.executeCommandBuffer()
        #expect(console.execution(of: .clientGame) == .translated)
        #expect(console.execution(of: .userInterface) == .interpreted)
    }

    /// Names for the procedures of ``twoProcedures()``, with lines that name nothing.
    private static let symbols = QVMSymbols(text: "0 0 vmMain\n1 7 notCode\n0 7 twice\nrubbish\n0 zz x\n")

    /// Returns a program whose first procedure calls its second one twice, followed by the start of a third.
    ///
    /// - Returns: The program.
    /// - Throws: A `MalformedDataError` if it can't be read.
    private static func twoProcedures() throws -> QVMProgram {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(8, "twice")
        assembler.add(5)
        assembler.add(7)
        assembler.add(8, "twice")
        assembler.add(5)
        assembler.add(4, 8)
        assembler.label("twice")
        assembler.add(3, 8)
        assembler.add(8, 5)
        assembler.add(4, 8)
        assembler.add(3, 8)
        return try QVMProgram(contents: assembler.contents, file: "")
    }

    @Test("A profile counts each procedure's own instructions")
    func profile() throws {
        var machine = VirtualMachine(program: try Self.twoProcedures(), name: "ui", handler: ProgramHost())
        #expect(machine.takeProfile() == nil)
        machine.startProfiling()
        _ = try machine.call(0)
        let taken = machine.takeProfile(symbols: Self.symbols)
        let profile = try #require(taken)
        #expect(profile.total == 13)
        let table = """
             0%         0 procedure 10
            46%         6 twice
            53%         7 vmMain
                       13 total

            """
        #expect(profile.text == table)
        #expect(machine.takeProfile() == nil)
    }

    @Test("A listing names the procedures and the places that are called")
    func listing() throws {
        #expect(
            try Self.twoProcedures().listing(of: 0, symbols: Self.symbols) == """
                vmMain:
                       0  ENTER 8
                       1  CONST 7  ; twice
                       2  CALL
                       3  POP
                       4  CONST 7  ; twice
                       5  CALL
                       6  LEAVE 8

                """)
    }
}
