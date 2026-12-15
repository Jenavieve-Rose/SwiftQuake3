// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

/// Compares the port of the bytecode's own C library with id's `bg_lib.c`, staged with the bytecode's float rules
/// (`movement-library.txt`, made by `Reference/library.py`).
@Suite("Bytecode library", .tags(.parity))
struct LibraryTests {
    @Test("Sorting, random numbers, number reading and vsprintf give id's results")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "movement-library.txt")
        for step in trace.steps {
            #expect(try Self.rows(for: step) == step.rows, "\(step)")
        }
        #expect(trace.steps.count == 91)
    }

    /// Returns the rows the port writes for one step of the trace, as `Reference/id/library.c` writes them.
    ///
    /// - Parameter step: The step: `sort`, `rand`, `atoi`, `atof`, `scanf`, `scani` or `format`.
    /// - Returns: The rows, as fields.
    /// - Throws: An expectation's error when the step's verb is unknown.
    static func rows(for step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "rand":
            let seed = try #require(UInt32(step.field(0)))
            var random = GameRandom(seed: Int32(bitPattern: seed))
            return (0..<step.number(1)).map { _ in
                let draw = random.next()
                let fraction = random.fraction()
                let signedFraction = random.signedFraction()
                return ["draw", "\(draw)", Self.bits(fraction), Self.bits(signedFraction)]
            }
        case "sort":
            var values = step.fields.first.map { $0.split(separator: ",").compactMap { Int32($0) } } ?? []
            QVMLibrary.sort(&values, count: values.count, by: Self.compareRanks)
            return [["sorted"] + values.map { "\($0)" }]
        case "atoi": return [["integer", "\(QVMLibrary.integer(from: step.field(0)))"]]
        case "atof": return [["float", Self.bits(QVMLibrary.float(from: step.field(0)))]]
        case "scanf":
            return [["floats"] + QVMLibrary.floats(from: step.field(1), count: step.number(0)).map(Self.bits)]
        case "scani":
            return [["integers"] + QVMLibrary.integers(from: step.field(1), count: step.number(0)).map { "\($0)" }]
        case "format":
            let arguments = try step.fields.dropFirst().map(Self.argument)
            return [["text", QVMFormat.format(step.field(0), arguments: arguments)]]
        default:
            Issue.record("Unknown verb \(step.verb)")
            return []
        }
    }

    /// Compares two numbers as `Reference/id/library.c` does, the way `SortRanks` (`g_main.c`) compares players.
    ///
    /// A number whose last digit is 0 or 5 goes after any other, whichever side it is on, so the comparison isn't
    /// an order; the rest go in order of their tens.
    ///
    /// - Parameters:
    ///   - first: One number.
    ///   - second: The other.
    /// - Returns: -1 when `first` goes first, 1 when `second` does, and 0 otherwise.
    static func compareRanks(_ first: Int32, _ second: Int32) -> Int {
        if first % 5 == 0 { return 1 }
        if second % 5 == 0 { return -1 }
        return first / 10 < second / 10 ? -1 : first / 10 > second / 10 ? 1 : 0
    }

    /// Returns the argument a `format` field stands for.
    ///
    /// - Parameter field: `i` and a whole number, `f` and a float's bits in hexadecimal, `s` and text, or `n`.
    /// - Returns: The argument.
    /// - Throws: An expectation's error when a number can't be read.
    static func argument(_ field: String) throws -> QVMArgument {
        let value = String(field.dropFirst())
        switch field.first {
        case "i": return .integer(try #require(Int32(value)))
        case "f": return .float(Float(bitPattern: try #require(UInt32(value, radix: 16))))
        case "s": return .string(value)
        default: return .string(nil)
        }
    }

    /// Returns a float's bits as the trace writes them.
    ///
    /// - Parameter value: The float.
    /// - Returns: Eight hexadecimal digits.
    static func bits(_ value: Float) -> String { value.bitPattern.eightHexadecimalDigits }
}
