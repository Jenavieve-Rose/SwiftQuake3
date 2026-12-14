// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Quake3VM
import Testing

/// The host of the programs that `Reference/virtualmachine.py` makes, as `virtualmachine.c` has it.
///
/// System call 0 mixes two numbers, 1 writes a word into the memory, 2 calls the module again, and 3 reads text.
final class ProgramHost: SystemCallHandler {
    /// Carries out a system call of a made-up program.
    ///
    /// - Parameters:
    ///   - number: Which call it is.
    ///   - arguments: The call's arguments.
    ///   - machine: The machine that waits.
    /// - Returns: The answer.
    /// - Throws: A fault of the nested call, or an unknown number.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        let first = arguments.integer(0, in: machine.memory)
        let second = arguments.integer(1, in: machine.memory)
        switch number {
        case 0: return first &* 31 &+ second
        case 1:
            machine.memory.writeInt32(second, at: first)
            return arguments.integer(2, in: machine.memory)
        case 2:
            let third = arguments.integer(2, in: machine.memory)
            do {
                return try machine.call(first, arguments: [second, third])
            } catch {
                throw error.reason
            }
        case 3:
            let count = arguments.count(1, in: machine.memory)
            return try machine.memory.withSpan(at: try arguments.address(0, in: machine.memory), count: count) {
                Int32($0.byteCount)
            }
        default: throw .unknownSystemCall(number)
        }
    }
}

/// The host of a retail module in the traces: it does nothing, and keeps a checksum of what it was asked.
final class SilentHost: SystemCallHandler {
    /// The number of calls so far.
    private(set) var callCount = 0

    /// The checksum of every call's number and first four arguments.
    private(set) var checksum = CRC32()

    /// The number of the call that reports an error.
    private let errorCall: Int32

    /// Creates a host.
    ///
    /// - Parameter errorCall: The number of the module's call that reports an error.
    init(errorCall: Int32) { self.errorCall = errorCall }

    /// Notes a system call and answers zero.
    ///
    /// - Parameters:
    ///   - number: Which call it is.
    ///   - arguments: The call's arguments.
    ///   - machine: The machine that waits.
    /// - Returns: Zero.
    /// - Throws: The module's own error.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        if number == errorCall { throw .host(.drop(try arguments.string(0, in: machine.memory))) }
        callCount += 1
        var bytes = ByteBuilder()
        bytes.append(number)
        for index in 0..<4 { bytes.append(arguments.integer(index, in: machine.memory)) }
        checksum.update(with: [UInt8](bytes.data))
        return 0
    }
}

/// Runs the steps of a virtual machine trace through the port and gives the rows that id's code gives.
///
/// ```swift
/// var replay = MachineReplay { module in try programs.contents(of: module) }
/// for step in trace.steps { #expect(try replay.run(step) == step.rows) }
/// ```
struct MachineReplay: ~Copyable {
    /// The machine of the last step that loaded one.
    private var machine: VirtualMachine?

    /// The host of the last retail module.
    private var silentHost: SilentHost?

    /// Returns a module's file by its name.
    private let program: (String) throws -> [UInt8]

    /// Returns the module as Swift, if there is any.
    private let translation: (QVMProgram) -> (any TranslatedModule.Type)?

    /// Creates a replay.
    ///
    /// - Parameters:
    ///   - program: Returns a module's file by its name.
    ///   - translation: Returns the module as Swift. Leave it out to interpret.
    init(
        program: @escaping (String) throws -> [UInt8],
        translation: @escaping (QVMProgram) -> (any TranslatedModule.Type)? = { _ in nil }
    ) {
        self.program = program
        self.translation = translation
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a trace.
    /// - Returns: The rows id's code gives when the port agrees with it, without what it printed.
    /// - Throws: The loader's error, an expectation's when no machine is loaded, or a fault.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        if step.verb == "vmload" || step.verb == "vmretail" {
            try load(step)
            return []
        }
        guard machine != nil else { return [] }
        switch step.verb {
        case "vmrestart":
            machine?.restart()
            return []
        case "image":
            let (size, checksum) = (machine?.memory.size ?? 0, machine?.memory.checksum ?? 0)
            return [["image", "\(size)", checksum.eightHexadecimalDigits]]
        case "vmcall": return callRows(step)
        case "operations": return [["results", try operationChecksum(step).eightHexadecimalDigits]]
        case "sequences":
            return try (step.number(0)..<(step.number(0) + step.number(1))).map { index in
                let second = machine?.memory.readInt32(at: 4) ?? 0
                let result = try machine?.call(Int32(index), arguments: [Int32(index * 7919), second]) ?? 0
                return [UInt32(bitPattern: result).eightHexadecimalDigits]
            }
        default: return []
        }
    }

    /// Makes the machine of a step.
    ///
    /// - Parameter step: A step `vmload` or `vmretail`, with the module's name.
    /// - Throws: The loader's error.
    private mutating func load(_ step: ReferenceTrace.Step) throws {
        let name = step.field(0)
        let program = try QVMProgram(contents: try program(name), file: "vm/\(name).qvm")
        silentHost = step.verb == "vmretail" ? SilentHost(errorCall: Int32(step.number(1))) : nil
        machine = VirtualMachine(
            program: program, name: name, handler: silentHost ?? ProgramHost(), translation: translation(program))
    }

    /// Calls a retail module.
    ///
    /// - Parameter step: A step `vmcall`, with the command and two arguments.
    /// - Returns: The result and what the host was asked, or that there was an error.
    private mutating func callRows(_ step: ReferenceTrace.Step) -> [[String]] {
        do {
            let arguments = [Int32(step.number(1)), Int32(step.number(2))]
            let result = try machine?.call(Int32(step.number(0)), arguments: arguments) ?? 0
            let checksum = silentHost?.checksum.value ?? 0
            return [["result", "\(result)", "\(silentHost?.callCount ?? 0)", checksum.eightHexadecimalDigits]]
        } catch {
            guard case .host = error.reason else { return [["\(error)"]] }
            return [["error"]]
        }
    }

    /// Runs one instruction on every pair of values.
    ///
    /// - Parameter step: A step `operations`, with the instruction's place and the number of values.
    /// - Returns: The checksum of the results.
    /// - Throws: A fault.
    private mutating func operationChecksum(_ step: ReferenceTrace.Step) throws -> UInt32 {
        var results = ByteBuilder()
        for first in 0..<Int32(step.number(1)) {
            for second in 0..<Int32(step.number(1)) {
                results.append(try machine?.call(Int32(step.number(0)), arguments: [first, second]) ?? 0)
            }
        }
        var checksum = CRC32()
        checksum.update(with: [UInt8](results.data))
        return checksum.value
    }
}

/// The programs that `Reference/virtualmachine.py` made, from the `Fixtures` folder.
enum MadePrograms {
    /// Returns the file of a program.
    ///
    /// - Parameter name: The program's name: `operations`, `sequences` or `faults`.
    /// - Returns: The file's bytes.
    /// - Throws: The file system's error when there is none.
    static func contents(of name: String) throws -> [UInt8] {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")
        return [UInt8](try Data(contentsOf: folder.appending(path: "\(name).qvm")))
    }
}
