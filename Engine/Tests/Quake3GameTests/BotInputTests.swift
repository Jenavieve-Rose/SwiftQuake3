// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Game

/// Runs the bot AI's view turning and user commands against id's `ai_main.c`, compiled to do its arithmetic as
/// the retail bytecode does (chunk 14.9a).
///
/// `Reference/botinput.py` writes `bot-input.tsv`: seeded inputs to `AngleDifference`, `BotChangeViewAngle`,
/// `BotChangeViewAngles` and `BotInputToUserCommand`, and their results, each float as its bits. Every result
/// of ``BotInputConversion`` must be equal to the bit.
@Suite("Bot input")
struct BotInputTests {
    /// Returns the rows of the fixture of one kind, each split into its fields after the kind.
    ///
    /// - Parameter kind: The first field of the rows wanted, such as `command`.
    /// - Returns: The rows' other fields, in order.
    /// - Throws: The file system's error when the fixture can't be read.
    static func rows(_ kind: String) throws -> [[Substring]] {
        try ReferenceTrace.lines(ofFixture: "bot-input.tsv").compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            return fields.first.map(String.init) == kind ? Array(fields.dropFirst()) : nil
        }
    }

    /// Returns the float whose bits a field holds in hex.
    ///
    /// ```swift
    /// BotInputTests.float("3f800000")  // 1.0
    /// ```
    ///
    /// - Parameter field: Eight hexadecimal digits.
    /// - Returns: The float, or NaN when the field isn't hexadecimal.
    static func float(_ field: Substring) -> Float {
        UInt32(field, radix: 16).map(Float.init(bitPattern:)) ?? .nan
    }

    /// Returns the integer a decimal field holds, or 0 when it holds none.
    ///
    /// - Parameter field: A decimal integer.
    /// - Returns: The integer.
    static func integer(_ field: Substring) -> Int32 { Int32(field) ?? 0 }

    /// Returns the vector of three float fields starting at an index.
    ///
    /// - Parameters:
    ///   - fields: The row's fields.
    ///   - index: The first component's index.
    /// - Returns: The vector.
    static func vector(_ fields: [Substring], at index: Int) -> Vector3 {
        Vector3(float(fields[index]), float(fields[index + 1]), float(fields[index + 2]))
    }

    /// Returns the bits of a vector's components, for comparing them exactly (NaN included).
    ///
    /// - Parameter vector: The vector.
    /// - Returns: Each component's bit pattern.
    static func bits(_ vector: Vector3) -> [UInt32] { [vector.x.bitPattern, vector.y.bitPattern, vector.z.bitPattern] }

    @Test("AngleDifference and BotChangeViewAngle are id's bit for bit")
    func angleHelpers() throws {
        let differences = try Self.rows("difference")
        #expect(differences.count == 400)
        for row in differences {
            let result = BotInputConversion.angleDifference(Self.float(row[0]), Self.float(row[1]))
            #expect(result.bitPattern == Self.float(row[2]).bitPattern, "\(row)")
        }
        let turns = try Self.rows("turn")
        #expect(turns.count == 400)
        for row in turns {
            let result = BotInputConversion.changedViewAngle(
                Self.float(row[0]), towards: Self.float(row[1]), speed: Self.float(row[2]))
            #expect(result.bitPattern == Self.float(row[3]).bitPattern, "\(row)")
        }
    }

    @Test("BotChangeViewAngles is id's bit for bit, challenged or not")
    func viewTurning() throws {
        let rows = try Self.rows("view")
        #expect(rows.count == 600)
        for row in rows {
            let hasEnemy = Self.integer(row[1]) != 0
            var view = BotView(
                angles: Self.vector(row, at: 5), ideal: Self.vector(row, at: 8), speeds: Self.vector(row, at: 11))
            BotInputConversion.changeView(
                &view, factor: hasEnemy ? Self.float(row[2]) : BotInputConversion.idleViewFactor,
                maximumChange: hasEnemy ? Self.float(row[3]) : BotInputConversion.idleMaximumChange,
                isChallenge: Self.integer(row[0]) != 0, thinkTime: Self.float(row[4]))
            #expect(Self.bits(view.angles) == Self.bits(Self.vector(row, at: 14)), "\(row)")
            #expect(Self.bits(view.ideal) == Self.bits(Self.vector(row, at: 17)), "\(row)")
            #expect(Self.bits(view.speeds) == Self.bits(Self.vector(row, at: 20)), "\(row)")
        }
    }

    @Test("BotInputToUserCommand is id's bit for bit")
    func userCommands() throws {
        let rows = try Self.rows("command")
        #expect(rows.count == 800)
        for row in rows {
            var input = BotInput()
            input.actions = BotActions(rawValue: Self.integer(row[0]))
            input.weapon = Self.integer(row[1])
            input.speed = Self.float(row[2])
            input.direction = Self.vector(row, at: 3)
            input.viewAngles = Self.vector(row, at: 6)
            let delta = SIMD3(Self.integer(row[9]), Self.integer(row[10]), Self.integer(row[11]))
            let command = BotInputConversion.userCommand(from: &input, deltaAngles: delta, time: Self.integer(row[12]))
            #expect(input.actions.rawValue == Self.integer(row[13]), "\(row)")
            #expect(input.speed.bitPattern == Self.float(row[14]).bitPattern, "\(row)")
            var expected = UserCommand()
            expected.serverTime = Self.integer(row[15])
            expected.angles = SIMD3(Self.integer(row[16]), Self.integer(row[17]), Self.integer(row[18]))
            expected.buttons = Self.integer(row[19])
            expected.weapon = UInt8(truncatingIfNeeded: Self.integer(row[20]))
            expected.forward = Int8(truncatingIfNeeded: Self.integer(row[21]))
            expected.right = Int8(truncatingIfNeeded: Self.integer(row[22]))
            expected.up = Int8(truncatingIfNeeded: Self.integer(row[23]))
            #expect(command == expected, "\(row)")
        }
    }
}
