// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of the bounds-checked reader and writer that every binary format goes through.
///
/// `ByteBuilder` makes the input, so the reader is not checked against the port's own writer alone.
@Suite("Binary reader and writer")
struct BinaryReaderTests {
    @Test("Values of every width are read little-endian, in order")
    func readsTypedValues() throws {
        var builder = ByteBuilder()
        builder.append(UInt8(0xFE))
        builder.append(Int16(-2))
        builder.append(UInt32(0x1234_5678))
        builder.append(Float(-1.5))
        var reader = BinaryReader(Array(builder.data), file: "test.bin")

        #expect(try reader.read(UInt8.self) == 0xFE)
        #expect(try reader.read(Int16.self) == -2)
        #expect(try reader.read(UInt32.self) == 0x1234_5678)
        #expect(try reader.readFloat() == -1.5)
        #expect(reader.isAtEnd)
        #expect(reader.offset == 11)
    }

    @Test("A vector is three floats")
    func readsVector() throws {
        var builder = ByteBuilder()
        for component: Float in [1, -2, 0.5] { builder.append(component) }
        var reader = BinaryReader(Array(builder.data), file: "test.bin")

        #expect(try reader.readVector() == Vector3(1, -2, 0.5))
    }

    @Test("Fixed-width text stops at its first zero and still consumes the field")
    func readsFixedWidthText() throws {
        var builder = ByteBuilder()
        builder.append(bytes: [0x61, 0xE9, 0, 0x7A])
        builder.append(text: "full", paddedTo: 4)
        var reader = BinaryReader(Array(builder.data), file: "test.bin")

        #expect(try reader.readText(width: 4) == "a\u{E9}")
        #expect(try reader.readText(width: 4) == "full")
    }

    @Test("Zero-terminated text needs its terminator")
    func readsTerminatedText() throws {
        var reader = BinaryReader([0x68, 0x69, 0, 0x78], file: "test.bin")

        #expect(try reader.readTerminatedText() == "hi")
        #expect(throws: MalformedDataError.self) { try reader.readTerminatedText() }
        #expect(reader.offset == 3, "a failed read leaves the reader where it was")
    }

    @Test("Reading past the end names the file, the section and the offset, and reads nothing")
    func reportsTruncation() throws {
        var reader = BinaryReader([1, 2, 3], file: "maps/q3dm1.bsp", section: "planes")
        _ = try reader.read(UInt8.self)

        let error = #expect(throws: MalformedDataError.self) { try reader.read(Int32.self) }
        #expect(error?.file == "maps/q3dm1.bsp")
        #expect(error?.section == "planes")
        #expect(error?.offset == 1)
        #expect(error?.description == "maps/q3dm1.bsp, planes, offset 1: needs 4 bytes, 2 left")
        #expect(reader.offset == 1)
    }

    @Test("A subreader is limited to its range but reports offsets in the whole file")
    func readsSection() throws {
        let reader = BinaryReader([0, 1, 2, 3, 4, 5], file: "test.bin")
        var section = try reader.section("shaders", at: 2, count: 2)

        #expect(try section.read(UInt8.self) == 2)
        #expect(try section.read(UInt8.self) == 3)
        let error = #expect(throws: MalformedDataError.self) { try section.read(UInt8.self) }
        #expect(error?.section == "shaders")
        #expect(error?.offset == 4)
    }

    @Test("A section inside a section is measured from the inner one's start")
    func nestsSections() throws {
        let outer = try BinaryReader([0, 1, 2, 3, 4, 5], file: "test.bin").section("outer", at: 1, count: 4)
        var inner = try outer.section("inner", at: 2, count: 2)

        #expect(try inner.read(UInt8.self) == 3)
    }

    @Test(
        "A section outside the data is refused",
        arguments: [(-1, 2), (0, -1), (5, 2), (7, 0), (Int.max, 1), (1, Int.max)]
    )
    func refusesBadSection(offset: Int, count: Int) {
        let reader = BinaryReader([0, 1, 2, 3, 4, 5], file: "test.bin")

        #expect(throws: MalformedDataError.self) { try reader.section("bad", at: offset, count: count) }
    }

    @Test("Skipping and reading raw bytes are bounds-checked, negative counts included")
    func checksRawReads() throws {
        var reader = BinaryReader([1, 2, 3, 4], file: "test.bin")
        try reader.skip(1)

        #expect(try reader.readBytes(2) == [2, 3])
        #expect(throws: MalformedDataError.self) { try reader.skip(2) }
        #expect(throws: MalformedDataError.self) { try reader.skip(-1) }
        #expect(throws: MalformedDataError.self) { try reader.readBytes(-1) }
        #expect(reader.remaining == 1)
    }

    @Test("The writer produces the bytes the test builder does")
    func writesSameBytesAsBuilder() {
        var builder = ByteBuilder()
        builder.append(Int32(-46))
        builder.append(UInt16(0xBEEF))
        builder.append(Float(3.25))
        builder.append(text: "name", paddedTo: 6)
        builder.append(bytes: [9, 8])
        var writer = ByteWriter()
        writer.write(Int32(-46))
        writer.write(UInt16(0xBEEF))
        writer.write(Float(3.25))
        writer.write(text: "name", width: 6)
        writer.write(bytes: [9, 8])

        #expect(writer.bytes == Array(builder.data))
    }

    @Test("A part loaded by itself reports places in the whole file")
    func countsFromTheStartOfTheFile() throws {
        var reader = BinaryReader([1, 0, 2, 0, 3], file: "pak0.pk3", section: "directory", startingAt: 1000)
        #expect(try reader.read(UInt16.self) == 1 && reader.offset == 1002 && reader.remaining == 3)
        #expect(throws: MalformedDataError.self) { try reader.read(UInt32.self) }
        #expect(reader.malformed("bad").offset == 1002)
    }
}
