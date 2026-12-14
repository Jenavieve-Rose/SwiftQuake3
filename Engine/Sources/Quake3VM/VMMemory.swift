// SPDX-License-Identifier: GPL-2.0-or-later

/// A place in a program's memory, as the program passes it to the host.
///
/// Programs write "nowhere" as zero, so ``SystemCallArguments/address(_:in:)`` gives `nil` for that.
///
/// ```swift
/// let name = try machine.memory.string(at: address)
/// ```
public struct VMAddress: RawRepresentable, Hashable, Sendable {
    /// The distance in bytes from the start of the memory, before any mask.
    public let rawValue: Int32

    /// Creates an address from the program's number.
    ///
    /// - Parameter rawValue: The distance in bytes from the start of the memory.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Returns the address some bytes further on.
    ///
    /// ```swift
    /// let second = try memory.vector(at: axis.advanced(by: 12))
    /// ```
    ///
    /// - Parameter distance: The number of bytes.
    /// - Returns: The address.
    public func advanced(by distance: Int) -> VMAddress {
        VMAddress(rawValue: rawValue &+ Int32(truncatingIfNeeded: distance))
    }
}

/// The memory of a virtual machine: its variables, literals and program stack (`vm_t::dataBase`, `vm_local.h`).
///
/// Nothing in it is an address of the host. There are two ways in:
///
/// - The program's own loads and stores, such as ``readInt32(at:)``, mask each address to the memory's size as
///   `vm_interpreted.c` does, so every address means some byte of the memory.
/// - The host's accessors, such as ``string(at:)`` and ``withSpan(at:count:_:)``, check the whole range and throw
///   ``VMError/Reason/invalidAddress(_:)`` when it isn't all inside.
///
/// ```swift
/// machine.memory.writeInt32(7, at: 0x100)
/// let text = try machine.memory.string(at: VMAddress(rawValue: 0x200))
/// ```
public struct VMMemory: ~Copyable {
    /// The bytes, with four more that a word read across the end takes zeros from.
    @usableFromInline
    var bytes: UniqueArray<UInt8>

    /// The size less one, whose set bits are those that count in an address.
    @usableFromInline
    let mask: Int32

    /// The size in bytes, which is a power of two.
    public var size: Int { Int(mask) + 1 }

    /// Creates the memory that a program starts with.
    ///
    /// - Parameter program: The program.
    init(of program: borrowing QVMProgram) {
        mask = Int32(program.memorySize - 1)
        bytes = UniqueArray(repeating: 0, count: program.memorySize + 4)
        reset(to: program)
    }

    /// Writes a program's data and literals and clears the rest, as before its first instruction.
    ///
    /// - Parameter program: The program that the memory was made for.
    mutating func reset(to program: borrowing QVMProgram) {
        let count = program.initialMemory.count
        for index in 0..<count { bytes[index] = program.initialMemory[index] }
        for index in count..<bytes.count { bytes[index] = 0 }
    }

    /// Returns four bytes as a signed number (`OP_LOAD4`).
    ///
    /// - Parameter address: The address, which is masked. It need not be a multiple of four.
    /// - Returns: The number.
    @inlinable
    public func readInt32(at address: Int32) -> Int32 {
        bytes.span.bytes.load(fromByteOffset: Int(address & mask), as: Int32.self)
    }

    /// Returns two bytes as an unsigned number (`OP_LOAD2`).
    ///
    /// - Parameter address: The address, which is masked. It need not be even.
    /// - Returns: The number.
    @inlinable
    public func readUInt16(at address: Int32) -> Int32 {
        Int32(bytes.span.bytes.load(fromByteOffset: Int(address & mask), as: UInt16.self))
    }

    /// Returns a byte as an unsigned number (`OP_LOAD1`).
    ///
    /// - Parameter address: The address, which is masked.
    /// - Returns: The number.
    @inlinable
    public func readUInt8(at address: Int32) -> Int32 { Int32(bytes[Int(address & mask)]) }

    /// Writes four bytes (`OP_STORE4`).
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - address: The address, which is masked and rounded down to a multiple of four.
    @inlinable
    public mutating func writeInt32(_ value: Int32, at address: Int32) {
        var span = bytes.mutableSpan
        var raw = span.mutableBytes
        raw.storeBytes(of: value, toByteOffset: Int(address & mask & ~3), as: Int32.self)
    }

    /// Writes the lowest two bytes of a number (`OP_STORE2`).
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - address: The address, which is masked and rounded down to an even one.
    @inlinable
    public mutating func writeInt16(_ value: Int32, at address: Int32) {
        var span = bytes.mutableSpan
        var raw = span.mutableBytes
        raw.storeBytes(
            of: UInt16(truncatingIfNeeded: value), toByteOffset: Int(address & mask & ~1), as: UInt16.self)
    }

    /// Writes the lowest byte of a number (`OP_STORE1`).
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - address: The address, which is masked.
    @inlinable
    public mutating func writeInt8(_ value: Int32, at address: Int32) {
        bytes[Int(address & mask)] = UInt8(truncatingIfNeeded: value)
    }

    /// Copies a block of whole words (`OP_BLOCK_COPY`).
    ///
    /// A block that reaches past the end is cut short by id's own formula. It runs from the last word to the first,
    /// which matters when the blocks overlap.
    ///
    /// - Parameters:
    ///   - count: The size in bytes.
    ///   - source: The address to read from, which is masked.
    ///   - destination: The address to write to, which is masked.
    /// - Returns: `false`, with nothing copied, if an address or the size is not a multiple of four; otherwise,
    ///   `true`.
    @inlinable
    public mutating func copyBlock(_ count: Int32, from source: Int32, to destination: Int32) -> Bool {
        let source = source & mask
        let destination = destination & mask
        var count = ((source &+ count) & mask) &- source
        count = ((destination &+ count) & mask) &- destination
        guard (source | destination | count) & 3 == 0 else { return false }
        var offset = count &- 4
        while offset >= 0 {
            writeInt32(readInt32(at: source &+ offset), at: destination &+ offset)
            offset &-= 4
        }
        return true
    }
}
