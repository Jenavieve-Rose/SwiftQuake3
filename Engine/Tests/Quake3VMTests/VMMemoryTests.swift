// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// A host that runs a test's closure for every system call.
final class ClosureHost: SystemCallHandler {
    /// The closure: the number, the arguments and the waiting machine.
    private let body: (Int32, SystemCallArguments, inout VirtualMachine) throws(VMError.Reason) -> Int32

    /// Creates a host.
    ///
    /// - Parameter body: Carries out a system call. It receives what ``perform(_:_:in:)`` does.
    init(_ body: @escaping (Int32, SystemCallArguments, inout VirtualMachine) throws(VMError.Reason) -> Int32) {
        self.body = body
    }

    /// Runs the closure.
    ///
    /// - Parameters:
    ///   - number: Which call it is.
    ///   - arguments: The call's arguments.
    ///   - machine: The machine that waits.
    /// - Returns: What the closure returns.
    /// - Throws: What the closure throws.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        try body(number, arguments, &machine)
    }
}

/// Tests of the host's way into a module's memory, and of the arguments of system calls (T5.3 and T5.5).
@Suite("Virtual machine memory")
struct VMMemoryTests {
    /// The size of the memory of every machine here.
    private static let size: Int32 = 0x40000

    /// Returns a machine whose program makes one system call with the numbers it is called with.
    ///
    /// - Parameter host: Carries out the system call.
    /// - Returns: The machine. Its command is the system call's number.
    /// - Throws: The decoder's error.
    private static func machine(_ host: any SystemCallHandler) throws -> VirtualMachine {
        var assembler = QVMAssembler()
        assembler.data = [0, 0x0403_0201, 0x0807_0605]
        assembler.literals = Array("hello\0world\0".utf8)
        assembler.add(3, 48)
        for index in Int32(0)..<9 {
            assembler.add(9, .number(48 + 12 + 4 * index))
            assembler.add(29)
            assembler.add(33, .number(8 + 4 * index))
        }
        assembler.add(9, 56)
        assembler.add(29)
        assembler.add(49)
        assembler.add(5)
        assembler.add(4, 48)
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        #expect(program.memorySize == Int(size))
        return VirtualMachine(program: program, name: "test", handler: host)
    }

    /// Returns the reason that a call fails for.
    ///
    /// - Parameters:
    ///   - arguments: The system call's arguments.
    ///   - body: Carries out the system call.
    /// - Returns: The reason, or `nil` when the call returned.
    /// - Throws: The decoder's error.
    private static func reason(
        _ arguments: [Int32],
        _ body: @escaping (Int32, SystemCallArguments, inout VirtualMachine) throws(VMError.Reason) -> Int32
    ) throws -> VMError.Reason? {
        var machine = try machine(ClosureHost(body))
        do {
            _ = try machine.call(0, arguments: arguments)
            return nil
        } catch {
            return error.reason
        }
    }

    @Test("Arguments read as integers, floats, addresses, text and spans")
    func arguments() throws {
        var machine = try Self.machine(
            ClosureHost { number, arguments, machine throws(VMError.Reason) in
                #expect(number == 7)
                #expect(arguments.integer(0, in: machine.memory) == -3)
                #expect(arguments.float(1, in: machine.memory) == 2.5)
                #expect(try arguments.string(2, in: machine.memory) == "hello")
                #expect(arguments.optionalAddress(3, in: machine.memory) == nil)
                let span = try arguments.address(4, in: machine.memory)
                #expect(arguments.count(5, in: machine.memory) == 8)
                let sum = try machine.memory.withSpan(at: span, count: 8) { bytes in
                    bytes.byteOffsets.reduce(0) { $0 + Int(bytes.load(fromByteOffset: $1, as: UInt8.self)) }
                }
                #expect(sum == 36)
                #expect(arguments.integer(8, in: machine.memory) == 99)
                return 41
            })
        let numbers = [-3, VMArithmetic.bits(2.5), 12, 0, 4, 8, 0, 0, 99]
        #expect(try machine.call(7, arguments: numbers) == 41)
    }

    @Test("A range that isn't all inside is refused, and nothing changes")
    func badRanges() throws {
        let last = Self.size - 4
        let ranges: [[Int32]] = [[last, 5], [4, Self.size], [4, -1], [last, .max], [4, .min], [0, 4]]
        for arguments in ranges {
            let reason = try Self.reason(arguments) { _, arguments, machine throws(VMError.Reason) in
                let address = try arguments.address(0, in: machine.memory)
                return try machine.memory.withSpan(at: address, count: arguments.count(1, in: machine.memory)) { _ in 0
                }
            }
            #expect(reason == .invalidAddress(arguments[0]), "\(arguments)")
            let before = try Self.machine(ProgramHost()).memory.checksum
            var machine = try Self.machine(ProgramHost())
            let address = VMAddress(rawValue: arguments[0])
            if arguments[1] >= 0, arguments[1] <= Self.size, arguments[0] != 0 {
                let bytes = [UInt8](repeating: 1, count: Int(arguments[1]))
                #expect(throws: VMError.Reason.invalidAddress(arguments[0])) {
                    try machine.memory.writeBytes(bytes, at: address)
                }
            }
            #expect(machine.memory.checksum == before)
        }
        // The whole memory but the first word, and the last word, are inside.
        for arguments in [[Int32(4), Self.size - 4], [last, 4], [last + Self.size, 4]] {
            let reason = try Self.reason(arguments) { _, arguments, machine throws(VMError.Reason) in
                let address = try arguments.address(0, in: machine.memory)
                return try machine.memory.withSpan(at: address, count: arguments.count(1, in: machine.memory)) { _ in 0
                }
            }
            #expect(reason == nil)
        }
    }

    @Test("Text is written cut to fit, and text without an end is refused")
    func strings() throws {
        var machine = try Self.machine(ProgramHost())
        let address = VMAddress(rawValue: 0x100)
        try machine.memory.writeString("caf\u{E9} noir", at: address, capacity: 6)
        #expect(try machine.memory.string(at: address) == "caf\u{E9} ")
        try machine.memory.writeString("a", at: address, capacity: 6)
        #expect(machine.memory.readInt32(at: 0x102) == 0)
        try machine.memory.writeString("lost", at: address, capacity: 0)
        #expect(try machine.memory.string(at: address) == "a")
        let end = VMAddress(rawValue: Self.size - 3)
        try machine.memory.writeBytes([65, 66, 67], at: end)
        #expect(throws: VMError.Reason.invalidAddress(end.rawValue)) { try machine.memory.string(at: end) }
        #expect(throws: VMError.Reason.invalidAddress(end.rawValue)) {
            try machine.memory.writeString("x", at: end, capacity: 4)
        }
    }

    @Test("A block copy between addresses that aren't whole words is refused, and copies nothing")
    func misalignedBlockCopy() throws {
        for (count, source, destination) in [
            (Int32(8), Int32(0x102), Int32(0x200)), (8, 0x100, 0x202), (6, 0x100, 0x200),
        ] {
            var machine = try Self.machine(ProgramHost())
            machine.memory.writeInt32(-1, at: 0x100)
            let before = machine.memory.checksum
            let isCopied = machine.memory.copyBlock(count, from: source, to: destination)
            #expect(!isCopied)
            #expect(machine.memory.checksum == before)
        }
    }

    @Test("A vector keeps its place, whether or not the address is a multiple of four")
    func vectors() throws {
        var machine = try Self.machine(ProgramHost())
        for start in [Int32(0x100), 0x201] {
            let address = VMAddress(rawValue: start)
            try machine.memory.writeVector(Vector3(1.5, -2, 0x1p-149), at: address)
            #expect(try machine.memory.vector(at: address) == Vector3(1.5, -2, 0x1p-149))
        }
        let end = VMAddress(rawValue: Self.size - 8)
        #expect(throws: VMError.Reason.invalidAddress(end.rawValue)) { try machine.memory.vector(at: end) }
    }

    @Test("A word read across the end takes zeros, not the host's memory")
    func readAcrossTheEnd() throws {
        var machine = try Self.machine(ProgramHost())
        machine.memory.writeInt32(-1, at: Self.size - 4)
        #expect(machine.memory.readInt32(at: -1) == 0xFF)
        #expect(machine.memory.readInt32(at: -2) == 0xFFFF)
        #expect(machine.memory.readUInt16(at: -1) == 0xFF)
        #expect(machine.memory.readUInt8(at: -1) == 0xFF)
    }

    @Test("A block copy that would cross the end is cut short by id's formula")
    func blockCopyAtTheEnd() throws {
        var machine = try Self.machine(ProgramHost())
        for index in Int32(0)..<8 { machine.memory.writeInt32(index + 1, at: 0x100 + 4 * index) }
        let reachesTheEnd = machine.memory.copyBlock(16, from: 0x100, to: Self.size - 8)
        #expect(reachesTheEnd)
        #expect(machine.memory.readInt32(at: Self.size - 8) == 0)
        let overlaps = machine.memory.copyBlock(16, from: 0x100, to: 0x104)
        #expect(overlaps)
        #expect((Int32(0)..<5).map { machine.memory.readInt32(at: 0x100 + 4 * $0) } == [1, 1, 2, 3, 4])
        // The other way round, the last word spreads, as it does in id's interpreter.
        let overlapsBelow = machine.memory.copyBlock(16, from: 0x104, to: 0x100)
        #expect(overlapsBelow)
        #expect((Int32(0)..<5).map { machine.memory.readInt32(at: 0x100 + 4 * $0) } == [4, 4, 4, 4, 4])
        // A size or an address that isn't a multiple of four is a fault, which the interpreter reports.
        let oddSize = machine.memory.copyBlock(6, from: 0x100, to: 0x200)
        let oddAddress = machine.memory.copyBlock(8, from: 0x102, to: 0x200)
        #expect(!oddSize && !oddAddress)
    }
}
