// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
public import Quake3Foundation

extension VMMemory {
    /// Returns where a range starts in the memory, if all of it is inside.
    ///
    /// - Parameters:
    ///   - address: The first byte. It is masked, as `VM_ArgPtr` does.
    ///   - count: The size in bytes.
    /// - Returns: The index of the first byte.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the range is negative or reaches past the end.
    private func start(of address: VMAddress, count: Int) throws(VMError.Reason) -> Int {
        let start = Int(address.rawValue & mask)
        guard count >= 0, count <= size - start else { throw .invalidAddress(address.rawValue) }
        return start
    }

    /// Calls a closure with some bytes of the memory, without copying them.
    ///
    /// ```swift
    /// let first = try memory.withSpan(at: address, count: 12) { $0.load(fromByteOffset: 0, as: Float.self) }
    /// ```
    ///
    /// - Parameters:
    ///   - address: The first byte.
    ///   - count: The size in bytes.
    ///   - body: Receives the bytes, which last until it returns.
    /// - Returns: What `body` returns.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the range isn't inside.
    public func withSpan<Result>(
        at address: VMAddress, count: Int, _ body: (RawSpan) -> Result
    ) throws(VMError.Reason) -> Result {
        let start = try start(of: address, count: count)
        return body(bytes.span.bytes.extracting(start..<(start + count)))
    }

    /// Returns a copy of some bytes.
    ///
    /// ```swift
    /// let contents = try machine.memory.readBytes(at: buffer, count: length)
    /// ```
    ///
    /// - Parameters:
    ///   - address: The first byte.
    ///   - count: The number of bytes.
    /// - Returns: The bytes.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the range isn't inside.
    public func readBytes(at address: VMAddress, count: Int) throws(VMError.Reason) -> [UInt8] {
        let start = try start(of: address, count: count)
        return (start..<(start + count)).map { bytes[$0] }
    }

    /// Writes bytes.
    ///
    /// ```swift
    /// try machine.memory.writeBytes(contents, at: buffer)
    /// ```
    ///
    /// - Parameters:
    ///   - source: The bytes.
    ///   - address: Where the first one goes.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when they don't all fit, and then none is written.
    public mutating func writeBytes(_ source: [UInt8], at address: VMAddress) throws(VMError.Reason) {
        let start = try start(of: address, count: source.count)
        for (index, byte) in source.enumerated() { bytes[start + index] = byte }
    }

    /// Sets bytes to one value (`memset`).
    ///
    /// - Parameters:
    ///   - address: The first byte.
    ///   - count: The size in bytes.
    ///   - value: The value.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the range isn't inside.
    mutating func fill(at address: VMAddress, count: Int, with value: UInt8) throws(VMError.Reason) {
        let start = try start(of: address, count: count)
        for index in start..<(start + count) { bytes[index] = value }
    }

    /// Copies bytes, which may overlap (`memcpy`).
    ///
    /// - Parameters:
    ///   - count: The size in bytes.
    ///   - source: The first byte to read.
    ///   - destination: The first byte to write.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when either range isn't inside, and then nothing is copied.
    mutating func copy(
        _ count: Int, from source: VMAddress, to destination: VMAddress
    ) throws(VMError.Reason) {
        let from = try start(of: source, count: count)
        let to = try start(of: destination, count: count)
        if to <= from {
            for offset in 0..<count { bytes[to + offset] = bytes[from + offset] }
        } else {
            for offset in (0..<count).reversed() { bytes[to + offset] = bytes[from + offset] }
        }
    }

    /// Copies text into a buffer and fills the rest with zeros (`strncpy`).
    ///
    /// As in C, text that fills the buffer gets no zero at its end.
    ///
    /// - Parameters:
    ///   - count: The buffer's size in bytes.
    ///   - source: The text.
    ///   - destination: The buffer.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the buffer isn't inside, or the text runs out of the memory.
    mutating func copyString(
        _ count: Int, from source: VMAddress, to destination: VMAddress
    ) throws(VMError.Reason) {
        let from = try start(of: source, count: 1)
        let to = try start(of: destination, count: count)
        var length = 0
        while length < count, from + length < size, bytes[from + length] != 0 {
            bytes[to + length] = bytes[from + length]
            length += 1
        }
        guard length == count || from + length < size else { throw .invalidAddress(source.rawValue) }
        for index in (to + length)..<(to + count) { bytes[index] = 0 }
    }

    /// Returns the text at an address, up to its zero byte.
    ///
    /// - Parameter address: The first character.
    /// - Returns: The text, one scalar to a byte.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the memory ends before the text.
    public func string(at address: VMAddress) throws(VMError.Reason) -> String {
        let start = try start(of: address, count: 1)
        var text: [UInt8] = []
        for index in start..<size {
            if bytes[index] == 0 { return String(gameBytes: text) }
            text.append(bytes[index])
        }
        throw .invalidAddress(address.rawValue)
    }

    /// Writes text into a buffer of the program, cut to fit, with a zero byte at its end (`Q_strncpyz`).
    ///
    /// ```swift
    /// try machine.memory.writeString(value, at: buffer, capacity: 256)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - address: The buffer.
    ///   - capacity: The buffer's size in bytes, with the zero. Nothing is written when it is zero.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when the buffer isn't inside.
    public mutating func writeString(
        _ text: String, at address: VMAddress, capacity: Int
    ) throws(VMError.Reason) {
        _ = try start(of: address, count: capacity)
        guard capacity > 0 else { return }
        let characters = text.gameBytes.prefix(capacity - 1)
        try writeBytes(characters + Array(repeating: 0, count: capacity - characters.count), at: address)
    }

    /// Returns three floats.
    ///
    /// - Parameter address: The first of them.
    /// - Returns: The vector.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when it isn't all inside.
    public func vector(at address: VMAddress) throws(VMError.Reason) -> Vector3 {
        try withSpan(at: address, count: 12) { bytes in
            Vector3(
                bytes.load(fromByteOffset: 0, as: Float.self), bytes.load(fromByteOffset: 4, as: Float.self),
                bytes.load(fromByteOffset: 8, as: Float.self))
        }
    }

    /// Writes three floats.
    ///
    /// - Parameters:
    ///   - vector: The vector.
    ///   - address: Where its first component goes.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when it isn't all inside.
    public mutating func writeVector(_ vector: Vector3, at address: VMAddress) throws(VMError.Reason) {
        var words: [UInt8] = []
        for index in 0..<3 {
            let pattern = vector[index].bitPattern
            for shift in 0..<4 { words.append(UInt8(truncatingIfNeeded: pattern >> (8 * shift))) }
        }
        try writeBytes(words, at: address)
    }

    /// The CRC-32 of the whole memory, to compare two machines.
    ///
    /// - Complexity: O(*n*), where *n* is ``size``.
    public var checksum: UInt32 {
        var checksum = CRC32()
        var contents: [UInt8] = []
        contents.reserveCapacity(size)
        for index in 0..<size { contents.append(bytes[index]) }
        checksum.update(with: contents)
        return checksum.value
    }
}
