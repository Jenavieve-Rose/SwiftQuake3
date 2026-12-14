// SPDX-License-Identifier: GPL-2.0-or-later
import Compression
import Foundation
import Quake3Foundation

/// A reader of DEFLATE data (RFC 1951) that inflates only as much as is asked for.
///
/// Apple's Compression framework does the work that zlib did inside id's `unzip.c`. Bad data throws, and no
/// read returns more than its caller asked for, so a stream can't inflate without limit.
///
/// ```swift
/// var stream = try DeflateStream(in: file, at: 78, count: 3115, for: "default.cfg")
/// let start = try stream.read(upTo: 1024)
/// ```
struct DeflateStream {
    /// The compressed bytes that the filter hasn't taken yet.
    ///
    /// It is a class because the filter's closure moves it forward while the stream holds the filter.
    private final class Source {
        /// The file that holds the stream.
        let file: RandomAccessFile

        /// The stream's name for error messages.
        let section: String

        /// The distance in bytes from the start of the file to the next byte to take.
        var offset: Int

        /// The distance in bytes from the start of the file to the stream's end.
        let end: Int

        /// Creates a source.
        ///
        /// - Parameters:
        ///   - file: The file that holds the stream.
        ///   - offset: The distance in bytes from the start of the file to the stream.
        ///   - count: The stream's size in bytes.
        ///   - section: The stream's name for error messages.
        init(file: RandomAccessFile, offset: Int, count: Int, section: String) {
            self.file = file
            self.section = section
            self.offset = offset
            end = offset + count
        }

        /// Returns the next compressed bytes.
        ///
        /// - Parameter count: The most bytes to return.
        /// - Returns: The bytes, or `nil` at the stream's end.
        /// - Throws: `MalformedDataError` when the file can't be read.
        func next(_ count: Int) throws(MalformedDataError) -> Data? {
            let count = min(count, end - offset)
            guard count > 0 else { return nil }
            defer { offset += count }
            return try file.read(at: offset, count: count, for: section)
        }
    }

    /// The compressed bytes and how far they have been taken.
    private let source: Source

    /// The decompressor, which asks ``source`` for input.
    private let filter: InputFilter<Data>

    /// Creates a reader at the start of a stream.
    ///
    /// - Parameters:
    ///   - file: The file that holds the stream.
    ///   - offset: The distance in bytes from the start of the file to the stream.
    ///   - count: The stream's size in bytes. Nothing after it is read.
    ///   - section: The stream's name for error messages.
    /// - Throws: `MalformedDataError` when the decompressor can't start.
    init(in file: RandomAccessFile, at offset: Int, count: Int, for section: String) throws(MalformedDataError) {
        let source = Source(file: file, offset: offset, count: count, section: section)
        self.source = source
        do {
            filter = try InputFilter(.decompress, using: .zlib) { try source.next($0) }
        } catch {
            throw MalformedDataError(file: file.name, section: section, offset: offset, reason: "can't be inflated")
        }
    }

    /// Inflates the next bytes.
    ///
    /// - Parameter count: The most bytes to return, more than zero.
    /// - Returns: One to `count` bytes, or none at the stream's end.
    /// - Throws: `MalformedDataError` when the data is not a DEFLATE stream or stops before its end.
    func read(upTo count: Int) throws(MalformedDataError) -> Data {
        do {
            return try filter.readData(ofLength: count) ?? Data()
        } catch let error as MalformedDataError {
            throw error
        } catch {
            throw MalformedDataError(
                file: source.file.name, section: source.section, offset: source.offset, reason: "bad DEFLATE data")
        }
    }
}
