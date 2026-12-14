// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Tests messages with their own expectations: every width, the limits, and data that someone made up.
@Suite("Messages")
struct MessageTests {
    @Test("Numbers of every width come back, with and without a sign")
    func numbersComeBack() throws {
        var generator = SeededGenerator(seed: 1)
        let numbers = (0..<2000).map { index in
            (value: Int32(truncatingIfNeeded: generator.next()), width: index % 32 + 1)
        }
        var message = MessageWriter()
        for (value, width) in numbers { message.write(value, width: width) }
        let bytes = try message.finished()
        var plain = MessageReader(bytes)
        var signed = MessageReader(bytes)
        for (value, width) in numbers {
            let unused = Int32(32 - width)
            #expect(try signed.readSigned(width: width) == (value << unused) >> unused)
            let mask = UInt32.max >> UInt32(unused)
            #expect(try plain.read(width: width) == Int32(bitPattern: UInt32(bitPattern: value) & mask))
        }
    }

    @Test("Numbers of the three widths of plain bytes come back", arguments: [8, 16, 32])
    func plainNumbersComeBack(width: Int) throws {
        var generator = SeededGenerator(seed: UInt64(width))
        let numbers = (0..<200).map { _ in Int32(truncatingIfNeeded: generator.next()) >> Int32(32 - width) }
        var message = MessageWriter(mode: .bytes)
        for number in numbers { message.write(number, width: width) }
        let bytes = try message.finished()
        #expect(bytes.count == numbers.count * width / 8)
        var reader = MessageReader(bytes, mode: .bytes)
        for number in numbers { #expect(try reader.readSigned(width: width) == number) }
        #expect(throws: MalformedDataError.self) { try reader.read(width: 8) }
    }

    @Test("Plain bytes have the lowest byte first, and only three widths")
    func plainNumbersAreLittleEndian() throws {
        var message = MessageWriter(mode: .bytes)
        message.write(Int32(0x0102_0304))
        message.write(UInt16(0x0506))
        message.write(UInt8(7))
        #expect(try message.finished() == [4, 3, 2, 1, 6, 5, 7])
        message.write(1, width: 7)
        #expect(message.failure == .unsupportedWidth(7))
        var reader = MessageReader([1, 2, 3], mode: .bytes)
        #expect(throws: MalformedDataError.self) { try reader.read(width: 12) }
        #expect(reader.bitPosition == 0)
    }

    @Test("A width that isn't 1 to 32 is an error on both sides", arguments: [-1, 0, 33])
    func badWidths(width: Int) {
        var message = MessageWriter()
        message.write(1, width: width)
        #expect(throws: MessageError.unsupportedWidth(width)) { try message.finished() }
        var reader = MessageReader([0, 0, 0, 0, 0, 0, 0, 0])
        #expect(throws: MalformedDataError.self) { try reader.read(width: width) }
    }

    @Test("A message that overflows keeps its first failure")
    func overflow() {
        var generator = SeededGenerator(seed: 4)
        var message = MessageWriter(capacity: 100)
        for _ in 0..<1000 { message.write(Int32(truncatingIfNeeded: generator.next())) }
        message.write(0, width: 40)
        #expect(message.failure == .overflow(capacity: 100))
        #expect(throws: MessageError.overflow(capacity: 100)) { try message.finished() }
    }

    @Test("A message is never finished with more bytes than its size, however long its codes are")
    func longCodes() {
        var refusedCount = 0
        for byte in 0...255 as ClosedRange<UInt8> {
            let number = Int32(bitPattern: UInt32(byte) * 0x0101_0101)
            for start in 0..<8 {
                var message = MessageWriter(capacity: 100)
                for _ in 0..<start { message.write(true) }
                while message.capacity - message.count >= 4, message.failure == nil { message.write(number) }
                if let bytes = try? message.finished() {
                    #expect(bytes.count <= 100)
                } else {
                    refusedCount += 1
                }
            }
        }
        #expect(refusedCount > 0)
    }

    @Test("The first of two failures is the one that is thrown")
    func firstFailure() {
        var message = MessageWriter(capacity: 8)
        message.write(1, width: 40)
        for _ in 0..<10 { message.write(Int32.max) }
        #expect(throws: MessageError.unsupportedWidth(40)) { try message.finished() }
    }

    @Test("The shortest code has 2 bits, for the zero byte")
    func shortestCode() {
        let sizes = (0...255 as ClosedRange<UInt8>).map { byte in
            var buffer = BitBuffer()
            MessageCode.shared.append(byte, to: &buffer)
            return buffer.bitCount
        }
        #expect(sizes[0] == 2)
        #expect(sizes.min() == 2)
    }

    @Test("Text ends at a zero byte inside it")
    func textWithZero() throws {
        var message = MessageWriter(mode: .bytes)
        message.write("ab\0cd")
        #expect(try message.finished() == Array("ab\0".utf8))
    }

    @Test("A message cut off anywhere ends in an error, never past its end (A6.1)")
    func cutMessages() throws {
        var message = MessageWriter()
        for index in 0..<40 { message.write(Int32(index * 7919), width: index % 32 + 1) }
        let bytes = try message.finished()
        for count in 0..<bytes.count {
            var reader = MessageReader(Array(bytes.prefix(count)))
            #expect(throws: MalformedDataError.self) {
                for index in 0..<40 { _ = try reader.read(width: index % 32 + 1) }
            }
            #expect(reader.bitPosition <= count * 8)
        }
    }

    @Test("Random bytes never make a reader fail in another way, or read past the end (A6.1)")
    func randomMessages() {
        var generator = SeededGenerator(seed: 2)
        for _ in 0..<400 {
            let size = Int.random(in: 0...200, using: &generator)
            let bytes = (0..<size).map { _ in UInt8.random(in: 0...255, using: &generator) }
            var readers = Array(repeating: MessageReader(bytes), count: 4)
            while let entity = try? readers[0].readEntity(number: 1, from: EntityState()) {
                #expect(entity.number == 1)
            }
            while (try? readers[1].readPlayer(from: PlayerState())) != nil {}
            while (try? readers[2].readUserCommand(from: UserCommand(), key: 99)) != nil {}
            while !readers[3].readText().isEmpty {}
            for reader in readers { #expect(reader.bitPosition <= bytes.count * 8) }
            #expect(AdaptiveCompression.expand(bytes, limit: 1000).count <= 1000)
        }
    }

    @Test("Text that is too long leaves an empty one in its place")
    func longText() throws {
        var message = MessageWriter()
        let written = [
            message.write(String(repeating: "a", count: 1023)),
            message.write(String(repeating: "a", count: 1024)),
            message.write(String(repeating: "b", count: 8191), limit: .big),
            message.write(String(repeating: "b", count: 8192), limit: .big),
            message.write("end"),
        ]
        #expect(written == [true, false, true, false, true])
        var reader = MessageReader(try message.finished())
        // The longest text leaves its zero byte, which is the next text: so do id's readers, and the bytes depend on it.
        let sizes = [
            reader.readText().count, reader.readText().count, reader.readText().count,
            reader.readText(limit: .big).count, reader.readText(limit: .big).count, reader.readText(limit: .big).count,
        ]
        #expect(sizes == [1023, 0, 0, 8191, 0, 0])
        let last = [reader.readText(), reader.readText()]
        #expect(last == ["end", ""])
    }

    @Test("Plain bytes are read in groups, and never past the end")
    func plainBytes() throws {
        var reader = MessageReader([1, 2, 3, 4, 5], mode: .bytes)
        let first: UInt16 = try reader.read()
        #expect(first == 0x0201)
        #expect(try reader.readBytes(3) == [3, 4, 5])
        #expect(throws: MalformedDataError.self) { try reader.readBytes(1) }
        #expect(throws: MalformedDataError.self) { try reader.readBytes(-1) }
    }
}
