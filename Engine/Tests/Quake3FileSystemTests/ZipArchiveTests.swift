// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3FileSystem

/// Tests of reading archives, whole and damaged (T2.3 and T2.4).
@Suite("ZIP archives")
struct ZipArchiveTests {
    /// The folder the test's archives are in.
    private let workspace: TemporaryWorkspace

    /// Creates the test's folder.
    ///
    /// - Throws: The file system's error when the folder can't be made.
    init() throws { workspace = try TemporaryWorkspace() }

    /// Opens an archive made of some bytes.
    ///
    /// - Parameter data: The archive's bytes.
    /// - Returns: The archive.
    /// - Throws: `MalformedDataError` when the bytes are not an archive that can be read.
    private func open(_ data: Data) throws -> ZipArchive {
        try ZipArchive(at: try workspace.write(data, to: "test.pk3"), name: "baseq3/test.pk3")
    }

    /// Returns the error of opening an archive and reading its first file.
    ///
    /// - Parameter data: The archive's bytes.
    /// - Returns: The error, or `nil` when the file was read.
    /// - Throws: Any error that isn't a `MalformedDataError`.
    private func failure(of data: Data) throws -> MalformedDataError? {
        do {
            let archive = try open(data)
            _ = try archive.contents(of: try #require(archive.entries.first))
            return nil
        } catch let error as MalformedDataError {
            return error
        }
    }

    /// Returns an archive with one compressible file, `maps/a.bsp`, after a change to what it states.
    ///
    /// - Parameter change: The closure that changes the file's entry.
    /// - Returns: The archive's bytes.
    private func archive(changing change: (inout ZipBuilder.Entry) -> Void) -> Data {
        var builder = ZipBuilder()
        builder.add("maps/a.bsp", String(repeating: "brush ", count: 500))
        change(&builder.entries[0])
        return builder.data
    }

    @Test("CRC-32 of the standard check text, whole and in pieces")
    func checksum() {
        var whole = CRC32()
        whole.update(with: Array("123456789".utf8))
        var pieces = CRC32()
        pieces.update(with: Array("1234".utf8))
        pieces.update(with: [])
        pieces.update(with: Array("56789".utf8))
        #expect(whole.value == 0xCBF4_3926 && pieces == whole && CRC32().value == 0)
    }

    @Test("Each kind of DEFLATE stream from zlib inflates to the exact bytes", .tags(.parity))
    func inflatesFixtures() throws {
        let rows = try ReferenceTrace.lines(ofFixture: "deflate.tsv").map(ReferenceTrace.fields(of:))
        #expect(rows.count == 14)
        for row in rows {
            let size = try #require(Int(row[1]))
            let expected = Self.pattern(size: size, period: try #require(Int(row[2])))
            var builder = ZipBuilder()
            builder.add(row[0], [])
            let stream = try #require(Data(base64Encoded: row[4]))
            builder.entries[0].method = 8
            builder.entries[0].storedData = stream
            builder.entries[0].compressedSize = UInt32(stream.count)
            builder.entries[0].size = UInt32(size)
            builder.entries[0].checksum = try #require(UInt32(row[3], radix: 16))
            let archive = try open(builder.data)
            #expect(try archive.contents(of: archive.entries[0]) == expected, "\(row[0])")
            #expect(try Self.readInPieces(archive, limit: 10_007) == expected, "\(row[0]) in pieces")
        }
    }

    /// Returns the contents `Reference/deflate.py` compressed.
    ///
    /// - Parameters:
    ///   - size: The size in bytes.
    ///   - period: The number of bytes after which the contents repeat.
    /// - Returns: The bytes.
    private static func pattern(size: Int, period: Int) -> [UInt8] {
        var seed: UInt32 = 0
        let start = (0..<period).map { _ in
            seed = seed &* 69069 &+ 1
            return UInt8(truncatingIfNeeded: seed >> 16)
        }
        return (0..<size).map { start[$0 % period] }
    }

    /// Reads an archive's first file a little at a time.
    ///
    /// - Parameters:
    ///   - archive: The archive.
    ///   - limit: The most bytes to read at once.
    /// - Returns: The contents.
    /// - Throws: `MalformedDataError` when the data is damaged.
    private static func readInPieces(_ archive: ZipArchive, limit: Int) throws -> [UInt8] {
        var reader = try ZipEntryReader(of: archive.entries[0], in: archive.file)
        var bytes: [UInt8] = []
        while !reader.isAtEnd { bytes += try reader.read(upTo: limit) }
        return bytes
    }

    @Test("Stored and empty files, and an archive behind other bytes, are read")
    func readsOtherLayouts() throws {
        var builder = ZipBuilder()
        builder.add("stored.txt", "stored".gameBytes, isDeflated: false)
        builder.add("empty.txt", "")
        builder.add("deflated.txt", "deflated")
        builder.prefix = Data("#!/bin/sh\n".utf8)
        let archive = try open(builder.data)
        let texts = try archive.entries.map { String(gameBytes: try archive.contents(of: $0)) }
        #expect(texts == ["stored", "", "deflated"])
        #expect(archive.entries.map(\.name) == ["stored.txt", "empty.txt", "deflated.txt"])
    }

    @Test("An undamaged archive has no error, so the damage below is what is found")
    func readsTheUndamagedArchive() throws { #expect(try failure(of: archive { _ in }) == nil) }

    @Test("Wrong sizes, checksums and data are found where they are")
    func rejectsDamagedFiles() throws {
        let cases: [(reason: String, data: Data)] = [
            ("the CRC-32 is wrong", archive { $0.checksum ^= 1 }),
            ("goes on after its 2999 bytes", archive { $0.size -= 1 }),
            ("ends after 3000 of its 3001 bytes", archive { $0.size += 1 }),
            ("can't hold 400000000 bytes", archive { $0.size = 400_000_000 }),
            ("bad DEFLATE data", archive { $0.storedData = Data(repeating: 0xFF, count: $0.storedData.count) }),
            ("is encrypted", archive { $0.flags = 1 }),
            ("compression method 12", archive { $0.method = 12 }),
            ("ZIP64", archive { $0.size = .max }),
            ("runs into the directory", archive { $0.compressedSize = 1_000_000 }),
            ("can't hold", archive { $0.method = 0 }),
        ]
        for (reason, data) in cases {
            let error = try #require(try failure(of: data), "\(reason)")
            #expect(error.reason.contains(reason), "\(error)")
            #expect(error.file == "baseq3/test.pk3" && !error.section.isEmpty)
        }
        let checksumError = try #require(try failure(of: cases[0].data))
        #expect(checksumError.section == "maps/a.bsp" && checksumError.offset == 40)
    }

    @Test("A directory that is cut short, lies about its count or is missing is refused")
    func rejectsDamagedDirectories() throws {
        let whole = archive { _ in }
        #expect(try failure(of: whole.dropLast(10))?.section == "end record")
        #expect(try failure(of: whole.prefix(60))?.reason == "not found")
        #expect(try failure(of: Data())?.reason == "not found")
        #expect(try failure(of: ZipBuilder().data)?.reason == "the archive is empty")

        var builder = ZipBuilder()
        builder.add("a", "a")
        builder.statedCount = 2
        #expect(try failure(of: builder.data)?.reason.contains("2 entries can't fit") == true)
        builder.statedCount = .max
        #expect(try failure(of: builder.data)?.reason.contains("ZIP64") == true)

        // The name's length field of the only directory entry now reaches past the directory.
        var longName = whole
        let entry = whole.count - 22 - 46 - "maps/a.bsp".utf8.count
        longName[entry + 28] = 200
        let error = try #require(try failure(of: longName))
        #expect(error.section == "directory" && error.offset > entry)
    }

    @Test("Any one wrong byte gives an error or the true contents, and never more")
    func survivesEveryByteChange() throws {
        let whole = archive { _ in }
        for index in whole.indices {
            var damaged = whole
            damaged[index] ^= 0xFF
            guard let archive = try? open(damaged), let entry = archive.entries.first,
                let contents = try? archive.contents(of: entry)
            else { continue }
            #expect(contents == String(repeating: "brush ", count: 500).gameBytes, "byte \(index)")
        }
    }

    @Test("A file's own header must agree with the directory")
    func rejectsDisagreeingHeader() throws {
        var data = archive { _ in }
        data[22] ^= 1
        #expect(try failure(of: data)?.reason == "the header and the directory disagree")
        data = archive { _ in }
        data[0] = 0
        #expect(try failure(of: data)?.reason == "has no header")
    }
}
