// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A pinned capture from id's own code, as the steps that made it and what each step wrote.
///
/// `Reference/idcapture.py` runs a script through id's C files and writes a trace: each step of the script
/// again, as `> verb` and its fields, then the rows of output it caused. One file is therefore both a test's
/// input and its expected output. A suite runs every step of ``steps`` through the port and compares the rows
/// it gets with ``Step/rows``.
///
/// Fields are separated by tabs. A backslash is written `\\`, and a byte outside printable ASCII `\xNN`.
///
/// ```swift
/// for step in try ReferenceTrace(named: "text.txt").steps {
///     #expect(run(step) == step.rows, "\(step)")
/// }
/// ```
public struct ReferenceTrace: Sendable {
    /// One step of the script, and the rows id's code wrote while it ran.
    public struct Step: Sendable, CustomStringConvertible {
        /// The line of the trace the step is on, counted from 1, for failure messages.
        public let line: Int

        /// What the step does, such as `add` or `infoset`.
        public let verb: String

        /// The step's arguments, unescaped, one game byte to a character.
        public let fields: [String]

        /// The rows written during the step, each split into its unescaped fields.
        public fileprivate(set) var rows: [[String]]

        /// The step's line, verb and fields, for failure messages.
        public var description: String {
            "line \(line): \(verb) \(fields.map { String($0.prefix(60)) })"
        }

        /// Returns an argument, or an empty string when the step has fewer.
        ///
        /// ```swift
        /// let key = step.field(0)
        /// ```
        ///
        /// - Parameter index: The argument's position, from zero.
        /// - Returns: The argument's text.
        public func field(_ index: Int) -> String {
            index < fields.count ? fields[index] : ""
        }

        /// Returns an argument as a number, or zero when it is missing or not a number.
        ///
        /// ```swift
        /// let repeatCount = step.number(0)
        /// ```
        ///
        /// - Parameter index: The argument's position, from zero.
        /// - Returns: The argument's value.
        public func number(_ index: Int) -> Int {
            Int(field(index)) ?? 0
        }
    }

    /// The trace's steps, in order.
    public let steps: [Step]

    /// Reads a trace from the `Fixtures` folder beside the calling test file.
    ///
    /// ```swift
    /// let trace = try ReferenceTrace(named: "script-tokens.txt")
    /// ```
    ///
    /// - Parameters:
    ///   - name: The fixture's file name.
    ///   - testFile: The path of the test file. Leave it out.
    /// - Throws: The file system's error when the fixture can't be read.
    public init(named name: String, besideTestFile testFile: String = #filePath) throws {
        self.init(lines: try Self.lines(ofFixture: name, besideTestFile: testFile))
    }

    /// Creates a trace from its lines, for steps that a test writes itself.
    ///
    /// ```swift
    /// let trace = ReferenceTrace(lines: ["> mount"])
    /// ```
    ///
    /// - Parameter lines: The lines without their line breaks.
    public init(lines: [Substring]) {
        var steps: [Step] = []
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("> ") {
                let fields = Self.fields(of: line.dropFirst(2))
                steps.append(Step(line: index + 1, verb: fields[0], fields: Array(fields.dropFirst()), rows: []))
            } else if !steps.isEmpty {
                steps[steps.count - 1].rows.append(Self.fields(of: line))
            }
        }
        self.steps = steps
    }

    /// Returns the lines of a file in the `Fixtures` folder beside the calling test file.
    ///
    /// ```swift
    /// let rows = try ReferenceTrace.lines(ofFixture: "math.txt")
    /// ```
    ///
    /// - Parameters:
    ///   - name: The fixture's file name.
    ///   - testFile: The path of the test file. Leave it out.
    /// - Returns: The lines without their line breaks.
    /// - Throws: The file system's error when the fixture can't be read.
    public static func lines(
        ofFixture name: String, besideTestFile testFile: String = #filePath
    ) throws -> [Substring] {
        let fixture = URL(filePath: testFile).deletingLastPathComponent().appending(path: "Fixtures/\(name)")
        let text = try String(contentsOf: fixture, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
    }

    /// Returns the tab-separated fields of a line with their escapes undone.
    ///
    /// ```swift
    /// ReferenceTrace.fields(of: "print\\tHi\\x0a")  // ["print", "Hi\n"]
    /// ```
    ///
    /// - Parameter line: A line of a trace, without its line break.
    /// - Returns: At least one field.
    public static func fields(of line: Substring) -> [String] {
        line.split(separator: "\t", omittingEmptySubsequences: false).map(unescaped)
    }

    /// Returns a trace's line for some fields, with their escapes.
    ///
    /// ```swift
    /// ReferenceTrace.line(of: ["print", "Hi\n"])  // "print\tHi\\x0a"
    /// ```
    ///
    /// - Parameter fields: The fields, one game byte to a character.
    /// - Returns: The line, without a line break.
    public static func line(of fields: [String]) -> String {
        fields.map { field in
            field.gameBytes.map { byte in
                switch byte {
                case UInt8(ascii: "\\"): "\\\\"
                case 0x20...0x7E: String(UnicodeScalar(byte))
                default: "\\x" + String(UInt32(byte).eightHexadecimalDigits.suffix(2))
                }
            }.joined()
        }.joined(separator: "\t")
    }

    /// Returns `field` with `\\` and `\xNN` replaced by the bytes they stand for.
    ///
    /// - Parameter field: The escaped text.
    /// - Returns: The text, one game byte to a character.
    private static func unescaped(_ field: Substring) -> String {
        var bytes: [UInt8] = []
        var rest = field.utf8
        while let byte = rest.popFirst() {
            if byte != UInt8(ascii: "\\") {
                bytes.append(byte)
            } else if rest.popFirst() == UInt8(ascii: "x") {
                bytes.append(UInt8(Substring(rest.prefix(2)), radix: 16) ?? 0)
                rest = rest.dropFirst(2)
            } else {
                bytes.append(UInt8(ascii: "\\"))
            }
        }
        return String(gameBytes: bytes)
    }
}

extension UInt32 {
    /// The number as traces write it: eight lower-case hexadecimal digits, with leading zeros.
    public var eightHexadecimalDigits: String {
        let digits = String(self, radix: 16)
        return String(repeating: "0", count: 8 - digits.count) + digits
    }
}
