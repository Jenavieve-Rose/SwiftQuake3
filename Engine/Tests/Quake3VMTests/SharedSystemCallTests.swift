// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of the system calls that every module has.
@Suite("Shared system calls")
struct SharedSystemCallTests {
    /// A host that has nothing but the shared calls of one module.
    private final class SharedHost: SystemCallHandler {
        /// The module whose numbers count.
        private let module: VMModule

        /// Creates a host.
        ///
        /// - Parameter module: The module whose numbers count.
        init(_ module: VMModule) { self.module = module }

        /// Carries out a shared call.
        ///
        /// - Parameters:
        ///   - number: Which call it is.
        ///   - arguments: The call's arguments.
        ///   - machine: The machine that waits.
        /// - Returns: The answer.
        /// - Throws: The call's reason, or an unknown number.
        func perform(
            _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
        ) throws(VMError.Reason) -> Int32 {
            guard let call = SharedSystemCall(number: number, in: module) else { throw .unknownSystemCall(number) }
            return try call.perform(arguments, in: &machine.memory)
        }
    }

    /// Returns a machine whose program makes the system call that its command names.
    ///
    /// - Parameter module: The module whose numbers count.
    /// - Returns: The machine.
    /// - Throws: The decoder's error.
    private static func machine(_ module: VMModule = .game) throws -> VirtualMachine {
        var assembler = QVMAssembler()
        assembler.add(3, 24)
        for index in Int32(0)..<4 {
            assembler.add(9, .number(24 + 12 + 4 * index))
            assembler.add(29)
            assembler.add(33, .number(8 + 4 * index))
        }
        assembler.add(9, 32)
        assembler.add(29)
        assembler.add(49)
        assembler.add(5)
        assembler.add(4, 24)
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        return VirtualMachine(program: program, name: module.rawValue, handler: SharedHost(module))
    }

    @Test("Each module has its own numbers")
    func numbers() {
        #expect(SharedSystemCall(number: 107, in: .game) == .multiplyMatrices)
        #expect(SharedSystemCall(number: 110, in: .game) == .floor)
        #expect(SharedSystemCall(number: 111, in: .game) == .ceiling)
        #expect(SharedSystemCall(number: 112, in: .game) == nil)
        for module in [VMModule.clientGame, .userInterface] {
            #expect(SharedSystemCall(number: 107, in: module) == .floor)
            #expect(SharedSystemCall(number: 108, in: module) == .ceiling)
            #expect(SharedSystemCall(number: 109, in: module) == nil)
        }
        #expect(SharedSystemCall(number: 111, in: .clientGame) == .arcCosine)
        #expect(SharedSystemCall(number: 111, in: .userInterface) == nil)
        #expect(SharedSystemCall(number: 99, in: .game) == nil)
        #expect(SharedSystemCall(number: -1, in: .game) == nil)
    }

    @Test("Functions of floats are C's, rounded to single precision")
    func floats() throws {
        var game = try Self.machine()
        var client = try Self.machine(.clientGame)
        for value: Float in [0, 0.5, -0.25, 1, 3.7, -3.7, 1000.1] {
            let bits = [VMArithmetic.bits(value), VMArithmetic.bits(2)]
            #expect(VMArithmetic.float(try game.call(103, arguments: bits)) == Float(sin(Double(value))))
            #expect(VMArithmetic.float(try game.call(104, arguments: bits)) == Float(cos(Double(value))))
            #expect(VMArithmetic.float(try game.call(105, arguments: bits)) == Float(atan2(Double(value), 2)))
            #expect(VMArithmetic.float(try game.call(110, arguments: bits)) == value.rounded(.down))
            #expect(VMArithmetic.float(try game.call(111, arguments: bits)) == value.rounded(.up))
            let root = VMArithmetic.float(try game.call(106, arguments: bits))
            #expect(value < 0 ? root.isNaN : root == value.squareRoot())
            let angle = VMArithmetic.float(try client.call(111, arguments: bits))
            #expect(abs(value) > 1 ? angle.isNaN : angle == Float(acos(Double(value))))
        }
        #expect(VMArithmetic.float(try client.call(111, arguments: [VMArithmetic.bits(-1)])) == Float(3.14159265358979))
    }

    @Test("Memory is filled and copied, overlapping or not")
    func blocks() throws {
        var machine = try Self.machine()
        #expect(try machine.call(100, arguments: [0x101, 0x1FF, 3]) == 0)
        #expect(machine.memory.readInt32(at: 0x100) == Int32(bitPattern: 0xFFFF_FF00))
        #expect(machine.memory.readInt32(at: 0x104) == 0)
        try machine.memory.writeBytes([1, 2, 3, 4, 5], at: VMAddress(rawValue: 0x200))
        _ = try machine.call(101, arguments: [0x201, 0x200, 5])
        #expect(try Self.bytes(at: 0x200, count: 6, of: machine) == [1, 1, 2, 3, 4, 5])
        _ = try machine.call(101, arguments: [0x200, 0x201, 5])
        #expect(try Self.bytes(at: 0x200, count: 6, of: machine) == [1, 2, 3, 4, 5, 5])
    }

    /// Returns some bytes of a machine's memory.
    ///
    /// - Parameters:
    ///   - address: Where they begin.
    ///   - count: How many there are.
    ///   - machine: The machine.
    /// - Returns: The bytes.
    /// - Throws: `VMError.Reason.invalidAddress` when they aren't all inside.
    private static func bytes(
        at address: Int32, count: Int, of machine: borrowing VirtualMachine
    ) throws -> [UInt8] {
        try machine.memory.withSpan(at: VMAddress(rawValue: address), count: count) { span in
            span.byteOffsets.map { span.load(fromByteOffset: $0, as: UInt8.self) }
        }
    }

    @Test("Text is copied as strncpy does, with zeros to the end and none when it doesn't fit")
    func text() throws {
        var machine = try Self.machine()
        let source = VMAddress(rawValue: 0x100)
        try machine.memory.writeString("abc", at: source, capacity: 4)
        _ = try machine.call(100, arguments: [0x200, 0x7A, 8])
        #expect(try machine.call(102, arguments: [0x200, 0x100, 6]) == 0x200)
        #expect(try Self.bytes(at: 0x200, count: 8, of: machine) == [97, 98, 99, 0, 0, 0, 0x7A, 0x7A])
        _ = try machine.call(102, arguments: [0x204, 0x100, 2])
        #expect(try Self.bytes(at: 0x200, count: 8, of: machine) == [97, 98, 99, 0, 97, 98, 0x7A, 0x7A])
    }

    @Test("Vectors and matrices are those of q_math.c")
    func vectors() throws {
        var machine = try Self.machine()
        let angles = Angles(pitch: 10, yaw: 200, roll: 30)
        try machine.memory.writeVector(Vector3(10, 200, 30), at: VMAddress(rawValue: 0x100))
        _ = try machine.call(108, arguments: [0x100, 0x200, 0, 0x220])
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x200)) == angles.vectors.forward)
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x220)) == angles.vectors.up)
        #expect(machine.memory.readInt32(at: 0x210) == 0)
        _ = try machine.call(109, arguments: [0x300, 0x200])
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x300)) == angles.vectors.forward.perpendicular)
        let first = Axis(angles)
        let second = Axis(Angles(pitch: -40, yaw: 15, roll: 0))
        for (index, row) in [first.forward, first.left, first.up, second.forward, second.left, second.up].enumerated() {
            try machine.memory.writeVector(row, at: VMAddress(rawValue: 0x400 + 12 * Int32(index)))
        }
        _ = try machine.call(107, arguments: [0x400, 0x424, 0x500])
        let product = first.multiplied(by: second)
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x500)) == product.forward)
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x50C)) == product.left)
        #expect(try machine.memory.vector(at: VMAddress(rawValue: 0x518)) == product.up)
    }

    @Test("Text that runs out of the memory before its end is refused")
    func textWithoutEnd() throws {
        var machine = try Self.machine()
        // The call's own frame covers the end of the memory, so the text is the last argument and what follows it.
        let source = Int32(machine.memory.size) - 4
        machine.memory.writeInt32(0x4141_4141, at: source)
        do throws(VMError) {
            _ = try machine.call(102, arguments: [0x100, source, 8, 0, 0, 0, 0, 0, 0x4141_4141])
            Issue.record("The text was copied")
        } catch {
            #expect(error.reason == .invalidAddress(source))
        }
    }

    @Test(
        "A call outside the memory is refused, and changes nothing",
        arguments: [
            [100, 0x3FFFF, 1, 2], [100, 0, 1, 2], [100, 0x100, 1, -1], [101, 0x100, 0x3FFFF, 2],
            [101, 0x3FFFF, 0x100, 2],
            [102, 0x3FFFF, 0x100, 2], [102, 0x100, 0, 2], [107, 0x3FFF0, 0x100, 0x100], [108, 0x100, 0x3FFFC, 0, 0],
            [109, 0x3FFFC, 0x100],
        ])
    func outside(numbers: [Int32]) throws {
        var machine = try Self.machine()
        let before = machine.memory.readInt32(at: 0x3FFFC)
        var reason: VMError.Reason?
        do {
            _ = try machine.call(numbers[0], arguments: Array(numbers.dropFirst()))
        } catch {
            reason = error.reason
        }
        guard case .invalidAddress = reason else {
            Issue.record("\(numbers) gave \(String(describing: reason))")
            return
        }
        #expect(machine.memory.readInt32(at: 0x3FFFC) == before)
    }
}
