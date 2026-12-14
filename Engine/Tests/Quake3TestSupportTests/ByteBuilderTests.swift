// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3TestSupport
import Testing

/// Tests of the byte layouts that `ByteBuilder` writes.
///
/// Later suites trust the builder to make their fixtures, so its output is compared with bytes written out
/// by hand.
@Suite("ByteBuilder")
struct ByteBuilderTests {
    @Test("Integers and floats are written little-endian")
    func writesLittleEndianValues() {
        var builder = ByteBuilder()
        builder.append(UInt16(0x1234))
        builder.append(Int32(-2))
        builder.append(Float(1))

        #expect(Array(builder.data) == [0x34, 0x12, 0xFE, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x80, 0x3F])
        #expect(builder.count == 10)
    }

    @Test("Fixed-width text is zero-padded, and truncated when too long")
    func writesFixedWidthText() {
        var builder = ByteBuilder()
        builder.append(text: "IBSP", paddedTo: 6)
        builder.append(text: "textures/base_wall", paddedTo: 8)

        #expect(Array(builder.data.prefix(6)) == Array("IBSP".utf8) + [0, 0])
        #expect(Array(builder.data.suffix(8)) == Array("textures".utf8))
    }

    @Test("Text that exactly fills its field gets no padding, and a zero-width field writes nothing")
    func writesTextAtTheFieldBoundary() {
        var builder = ByteBuilder()
        builder.append(text: "IBSP", paddedTo: 4)
        builder.append(text: "ignored", paddedTo: 0)

        #expect(Array(builder.data) == Array("IBSP".utf8))
    }
}
