// SPDX-License-Identifier: GPL-2.0-or-later

/// What a virtual machine's host does for its module: a type that carries out system calls (`vm_t::systemCall`).
///
/// The server has one for the game, and the client one each for cgame and the user interface. A handler turns the
/// number into a case of its own enumeration of imports, or of ``SharedSystemCall`` for what every module has, and
/// switches over it.
///
/// ```swift
/// final class EchoHandler: SystemCallHandler {
///     func perform(
///         _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
///     ) throws(VMError.Reason) -> Int32 {
///         guard let call = EchoImport(rawValue: number) else { throw .unknownSystemCall(number) }
///         switch call {
///         case .print: print(try arguments.string(0, in: machine.memory))
///         }
///         return 0
///     }
/// }
/// ```
public protocol SystemCallHandler: AnyObject {
    /// Carries out a system call.
    ///
    /// - Parameters:
    ///   - number: Which call it is. Zero is the first.
    ///   - arguments: The call's arguments.
    ///   - machine: The machine that waits for the answer. The handler can read and write its memory, and call it.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason.unknownSystemCall` for a number it doesn't know, and any other reason to end the
    ///   call into the module.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32
}

/// The arguments of a system call, which are in the module's memory (`args`, `sv_game.c`).
///
/// ``VirtualMachine`` makes one for each call. Arguments are counted from zero, without the number of the call, so
/// argument 0 is id's `args[1]`. Bytecode has no types: the handler knows what each argument is.
///
/// ```swift
/// let name = try arguments.string(0, in: machine.memory)
/// let volume = arguments.float(1, in: machine.memory)
/// ```
public struct SystemCallArguments: Sendable {
    /// The address of the first argument.
    let frame: Int32

    /// Returns an argument as an integer.
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The number.
    public func integer(_ index: Int, in memory: borrowing VMMemory) -> Int32 {
        memory.readInt32(at: frame &+ 4 &* Int32(truncatingIfNeeded: index))
    }

    /// Returns an argument as a float (`VMF`).
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The number.
    public func float(_ index: Int, in memory: borrowing VMMemory) -> Float {
        VMArithmetic.float(integer(index, in: memory))
    }

    /// Returns an argument as an address, for a pointer that may be missing.
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The address, or `nil` for a null pointer.
    public func optionalAddress(_ index: Int, in memory: borrowing VMMemory) -> VMAddress? {
        let value = integer(index, in: memory)
        return value == 0 ? nil : VMAddress(rawValue: value)
    }

    /// Returns an argument as an address (`VMA`).
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The address. ``VMMemory`` checks it when it is used.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` for a null pointer.
    public func address(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> VMAddress {
        guard let address = optionalAddress(index, in: memory) else { throw .invalidAddress(0) }
        return address
    }

    /// Returns the text that an argument points to.
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The text.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` for a null pointer, or text that has no end.
    public func string(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> String {
        try memory.string(at: try address(index, in: memory))
    }

    /// Returns the size that an argument gives for a buffer.
    ///
    /// - Parameters:
    ///   - index: The argument's position, from zero.
    ///   - memory: The module's memory.
    /// - Returns: The number of bytes. A negative one is refused where it is used.
    public func count(_ index: Int, in memory: borrowing VMMemory) -> Int { Int(integer(index, in: memory)) }
}
