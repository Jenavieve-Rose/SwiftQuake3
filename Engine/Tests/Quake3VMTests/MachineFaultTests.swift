// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// A fault that `faults.qvm` makes, and what the machine says about it.
struct MadeFault: CustomTestStringConvertible, Sendable {
    /// The fault's place in `FAULTS` of `Reference/virtualmachine.py`.
    let index: Int32

    /// What must be reported.
    let reason: VMError.Reason

    /// The instruction that must be named.
    let opcode: Opcode

    /// The reason, for the test's name.
    var testDescription: String { "\(index): \(reason)" }

    /// Every fault, in order.
    static let all = [
        MadeFault(index: 0, reason: .invalidJump(1 << 20), opcode: .jump),
        MadeFault(index: 1, reason: .invalidJump(-5), opcode: .jump),
        MadeFault(index: 2, reason: .invalidJump(1 << 20), opcode: .call),
        MadeFault(index: 3, reason: .programStackOverflow, opcode: .enter),
        MadeFault(index: 4, reason: .unknownSystemCall(999), opcode: .call),
        MadeFault(index: 5, reason: .divisionByZero, opcode: .divide),
        MadeFault(index: 6, reason: .divisionByZero, opcode: .remainder),
        MadeFault(index: 7, reason: .divisionByZero, opcode: .divideUnsigned),
        MadeFault(index: 8, reason: .divisionByZero, opcode: .remainderUnsigned),
        MadeFault(index: 9, reason: .misalignedBlockCopy, opcode: .blockCopy),
        MadeFault(index: 10, reason: .budgetExhausted, opcode: .constant),
        MadeFault(index: 11, reason: .operandStackOverflow, opcode: .constant),
        MadeFault(index: 12, reason: .invalidJump(-2), opcode: .leave),
        MadeFault(index: 13, reason: .invalidAddress(-8), opcode: .call),
    ]
}

/// Tests of programs that do what they must not (T5.3 and T5.4).
@Suite("Virtual machine faults")
struct MachineFaultTests {
    /// Returns the fault that a call ends in.
    ///
    /// - Parameters:
    ///   - machine: The machine.
    ///   - command: The call's first number.
    /// - Returns: The fault, or `nil` when the call returned.
    private static func fault(of machine: inout VirtualMachine, _ command: Int32 = 0) -> VMError? {
        do {
            _ = try machine.call(command)
            return nil
        } catch {
            return error
        }
    }

    /// Returns a machine for a program that a test assembled.
    ///
    /// - Parameter assembler: The program.
    /// - Returns: The machine.
    /// - Throws: The decoder's error.
    private static func machine(_ assembler: QVMAssembler) throws -> VirtualMachine {
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        return VirtualMachine(program: program, name: "test", handler: ProgramHost())
    }

    @Test(
        "Each fault names the module, the instruction and the reason, and the machine goes on", arguments: MadeFault.all
    )
    func faults(_ expected: MadeFault) throws {
        let program = try QVMProgram(contents: try MadePrograms.contents(of: "faults"), file: "vm/faults.qvm")
        var machine = VirtualMachine(program: program, name: "faults", handler: ProgramHost())
        if expected.reason == .budgetExhausted { machine.instructionBudget = 100_000 }
        let first = try #require(Self.fault(of: &machine, expected.index))
        #expect(first.module == "faults")
        #expect(first.reason == expected.reason)
        #expect(program[first.programCounter].opcode == expected.opcode)
        // A fault leaves the program stack where the call found it, so the same call fails in the same way.
        if expected.reason == .budgetExhausted { machine.instructionBudget = 100_000 }
        #expect(Self.fault(of: &machine, expected.index) == first)
    }

    @Test("Values taken from an empty stack, and left on it, are faults")
    func operandStack() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(7)
        assembler.add(4, 8)
        var machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine) == VMError(module: "test", programCounter: 1, reason: .operandStackUnderflow))
        for count in [0, 2] {
            assembler = QVMAssembler()
            assembler.add(3, 8)
            for _ in 0..<count { assembler.add(8, 5) }
            assembler.add(4, 8)
            machine = try Self.machine(assembler)
            #expect(Self.fault(of: &machine)?.reason == .unbalancedOperandStack(count))
        }
    }

    @Test("A run past the last instruction is a fault")
    func pastTheEnd() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(8, 5)
        var machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine) == VMError(module: "test", programCounter: 2, reason: .invalidJump(2)))
    }

    @Test("A return into a frame above the call is a fault")
    func unbalancedFrame() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        // The return address after the first call's frame is the place of instruction 0.
        assembler.add(9, 12)
        assembler.add(8, 0)
        assembler.add(32)
        assembler.add(8, 1)
        assembler.add(4, 12)
        var machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine)?.reason == .unbalancedProgramStack)
    }

    @Test("A program with no room for its stack can't be called")
    func noRoom() throws {
        var assembler = QVMAssembler()
        assembler.uninitializedSize = 0
        assembler.add(3, 8)
        assembler.add(8, 5)
        assembler.add(4, 8)
        var machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine)?.reason == .programStackOverflow)
    }

    @Test("The last frame that fits is allowed, and one word more is not")
    func stackBoundary() throws {
        // The engine's own frame has 48 bytes, and the lowest address of the stack stays free.
        for (size, reason) in [(Int32(0x20000 - 52), nil), (0x20000 - 48, VMError.Reason.programStackOverflow)] {
            var assembler = QVMAssembler()
            assembler.add(3, .number(size))
            assembler.add(8, 5)
            assembler.add(4, .number(size))
            var machine = try Self.machine(assembler)
            #expect(Self.fault(of: &machine)?.reason == reason)
        }
    }

    @Test("An operand stack holds 255 values, and one more is a fault")
    func operandStackBoundary() throws {
        for (count, reason) in [(255, nil), (256, VMError.Reason.operandStackOverflow)] {
            var assembler = QVMAssembler()
            assembler.add(3, 8)
            for _ in 0..<count { assembler.add(8, 5) }
            for _ in 1..<count { assembler.add(7) }
            assembler.add(4, 8)
            var machine = try Self.machine(assembler)
            #expect(Self.fault(of: &machine)?.reason == reason)
        }
    }

    @Test("A call clears the word that id keeps free in the first frame")
    func spareWord() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(9, 12)
        assembler.add(29)
        assembler.add(4, 8)
        var machine = try Self.machine(assembler)
        machine.memory.writeInt32(99, at: -44)
        #expect(try machine.call(0) == 0)
    }

    @Test("A jump or a call right past the last instruction is a fault of the one that jumps")
    func jumpPastTheEnd() throws {
        for opcode in [UInt8(10), 5] {
            var assembler = QVMAssembler()
            assembler.add(3, 8)
            assembler.add(8, 3)
            assembler.add(opcode)
            var machine = try Self.machine(assembler)
            #expect(Self.fault(of: &machine) == VMError(module: "test", programCounter: 2, reason: .invalidJump(3)))
        }
    }

    @Test("A frame larger than the stack is a fault, and every store of a program stays inside its memory")
    func hugeFrame() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 0x7FFF_FFFC)
        assembler.add(8, 5)
        assembler.add(4, 0x7FFF_FFFC)
        var machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine)?.reason == .programStackOverflow)
        // Each store at addresses far outside, all of which the mask brings back in.
        assembler = QVMAssembler()
        assembler.add(3, 8)
        for address in [Int32.min, -1, .max, 0x40000, 0x7FFF_FFF1] {
            for store in UInt8(30)...32 {
                assembler.add(8, .number(address))
                assembler.add(8, 0x0101_0101)
                assembler.add(store)
                assembler.add(8, .number(address))
                assembler.add(store - 3)
                assembler.add(7)
            }
        }
        assembler.add(8, 5)
        assembler.add(4, 8)
        machine = try Self.machine(assembler)
        #expect(Self.fault(of: &machine)?.reason == nil)
    }

    @Test("The host's error ends the game unchanged, and a fault ends it as a drop")
    func engineErrors() {
        let host = VMError(module: "ui", programCounter: 1, reason: .host(.disconnect("bye")))
        #expect(host.engineError == .disconnect("bye"))
        let fault = VMError(module: "ui", programCounter: 12, reason: .divisionByZero)
        #expect(fault.engineError == .drop("ui, instruction 12: division by zero"))
    }

    @Test("A budget counts every instruction, those of a nested call among them, and faults once")
    func budget() throws {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(8, 5)
        assembler.add(4, 8)
        var machine = try Self.machine(assembler)
        machine.instructionBudget = 5
        #expect(try machine.call(0) == 5)
        #expect(machine.instructionBudget == 2)
        #expect(Self.fault(of: &machine) == VMError(module: "test", programCounter: 2, reason: .budgetExhausted))
        #expect(machine.instructionBudget == nil)
        #expect(Self.fault(of: &machine) == nil)
    }
}
