// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A map file's header: where each lump is and how many records it has (`dheader_t`, `qfiles.h`).
///
/// ``BSPFile`` makes one first. Because it checks every lump's place and size before anything is read, the
/// lumps can be decoded separately, in any order or at the same time, and each can check its indexes against
/// the ``count(of:)`` of another lump that isn't decoded yet.
///
/// ```swift
/// let directory = try BSPDirectory(contents: bytes, file: "maps/q3dm1.bsp")
/// let planes = try directory.records(of: .planes) { reader in try Plane(reading: &reader) }
/// ```
struct BSPDirectory: Sendable {
    /// The version of Quake III Arena's maps (`BSP_VERSION`).
    static let version: Int32 = 46

    /// A reader for each lump's data, in the order of ``BSPLump``.
    private let readers: [BinaryReader]

    /// Reads and checks a map's header.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the file isn't a version 46 map, or when a lump lies outside the file
    ///   or doesn't hold a whole number of records.
    init(contents: [UInt8], file: String) throws(MalformedDataError) {
        let whole = BinaryReader(contents, file: file)
        guard whole.remaining >= BSPLump.headerSize else { throw whole.malformed("too short for a map's header") }
        var header = try whole.section("header", at: 0, count: BSPLump.headerSize)
        let start = header
        guard try header.readText(width: 4) == "IBSP" else { throw start.malformed("not a map: no IBSP") }
        let beforeVersion = header
        let version = try header.read(Int32.self)
        guard version == Self.version else {
            throw beforeVersion.malformed("version \(version), not \(Self.version)")
        }
        var readers: [BinaryReader] = []
        for lump in BSPLump.allCases {
            let entry = header
            let offset = Int(try header.read(Int32.self))
            let length = Int(try header.read(Int32.self))
            guard offset >= 0, length >= 0, offset <= contents.count, length <= contents.count - offset else {
                throw entry.malformed("the \(lump.name) lump, \(length) bytes at \(offset), lies outside the file")
            }
            guard length.isMultiple(of: lump.recordSize) || lump == .lightmaps else {
                throw entry.malformed("the \(lump.name) lump has \(length) bytes, not a multiple of \(lump.recordSize)")
            }
            readers.append(try whole.section(lump.name, at: offset, count: length))
        }
        self.readers = readers
    }

    /// Returns a reader at the start of a lump.
    ///
    /// - Parameter lump: The lump.
    /// - Returns: The reader, which can read only that lump.
    func reader(of lump: BSPLump) -> BinaryReader { readers[lump.rawValue] }

    /// Returns the number of whole records in a lump.
    ///
    /// - Parameter lump: The lump.
    /// - Returns: The number, which the file's size bounds.
    func count(of lump: BSPLump) -> Int { reader(of: lump).remaining / lump.recordSize }

    /// Reads all of a lump's records.
    ///
    /// - Parameters:
    ///   - lump: The lump.
    ///   - read: Called for each record with a reader at its start. Reads the whole record and returns its value.
    /// - Returns: The records in file order.
    /// - Throws: The error of `read`.
    func records<Record>(
        of lump: BSPLump, reading read: (inout BinaryReader) throws(MalformedDataError) -> Record
    ) throws(MalformedDataError) -> [Record] {
        var reader = reader(of: lump)
        var records: [Record] = []
        let count = count(of: lump)
        records.reserveCapacity(count)
        for _ in 0..<count { records.append(try read(&reader)) }
        return records
    }

    /// Reads the index of a record in some lump, and checks that there is such a record.
    ///
    /// - Parameters:
    ///   - lump: The lump the index is for.
    ///   - reader: The reader at the index.
    /// - Returns: The index.
    /// - Throws: `MalformedDataError` when the lump has no such record.
    func index(into lump: BSPLump, from reader: inout BinaryReader) throws(MalformedDataError) -> Int {
        let start = reader
        let index = Int(try reader.read(Int32.self))
        guard index >= 0, index < count(of: lump) else {
            throw start.malformed("\(index) is not one of the \(count(of: lump)) \(lump.name)")
        }
        return index
    }

    /// Reads the position and the number of some records of a lump, and checks that they are there.
    ///
    /// - Parameters:
    ///   - lump: The lump the records are in.
    ///   - reader: The reader at the first record's index, which the number of records follows.
    /// - Returns: The records' indexes.
    /// - Throws: `MalformedDataError` when the lump doesn't have all the records.
    func range(in lump: BSPLump, from reader: inout BinaryReader) throws(MalformedDataError) -> Range<Int> {
        let start = reader
        let first = Int(try reader.read(Int32.self))
        let length = Int(try reader.read(Int32.self))
        // Without records the position means nothing, and id never looks at it.
        if length == 0 { return 0..<0 }
        guard first >= 0, length > 0, first + length <= count(of: lump) else {
            throw start.malformed("\(length) from \(first) are not all among the \(count(of: lump)) \(lump.name)")
        }
        return first..<(first + length)
    }
}

extension BinaryReader {
    /// Reads a box stored as six floats.
    ///
    /// - Returns: The box.
    /// - Throws: `MalformedDataError` when fewer than 24 bytes are left.
    mutating func readBounds() throws(MalformedDataError) -> Bounds {
        Bounds(minimum: try readVector(), maximum: try readVector())
    }

    /// Reads a box stored as six whole numbers.
    ///
    /// - Returns: The box.
    /// - Throws: `MalformedDataError` when fewer than 24 bytes are left.
    mutating func readWholeBounds() throws(MalformedDataError) -> Bounds {
        Bounds(minimum: try readWholeVector(), maximum: try readWholeVector())
    }

    /// Reads a point stored as three whole numbers.
    ///
    /// - Returns: The point.
    /// - Throws: `MalformedDataError` when fewer than 12 bytes are left.
    private mutating func readWholeVector() throws(MalformedDataError) -> Vector3 {
        Vector3(Float(try read(Int32.self)), Float(try read(Int32.self)), Float(try read(Int32.self)))
    }

    /// Reads two floats, such as a texture coordinate.
    ///
    /// - Returns: The pair in file order.
    /// - Throws: `MalformedDataError` when fewer than 8 bytes are left.
    mutating func readPair() throws(MalformedDataError) -> SIMD2<Float> {
        SIMD2(try readFloat(), try readFloat())
    }
}
