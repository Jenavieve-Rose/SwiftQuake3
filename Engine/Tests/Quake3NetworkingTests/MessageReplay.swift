// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3Networking

/// Runs the steps of a capture about single messages through the port.
///
/// Each step gives the rows that id's code wrote for it. The type has no cases because it is never instantiated.
enum MessageReplay {
    /// The verbs this type runs.
    static let verbs: Set = [
        "bits", "readbits", "fillbytes", "writetext", "longtext", "readtext", "compress", "compresspattern", "hashkey",
        "usercommand", "entity", "player",
    ]

    /// Runs a step.
    ///
    /// - Parameter step: A step with one of ``verbs``.
    /// - Returns: The rows. A print or an error of id's is only a row when the port has it too.
    /// - Throws: ``MessageError`` or ``MalformedDataError`` when the port refuses what id accepts.
    static func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "bits", "readbits", "fillbytes": try runBits(step)
        case "writetext", "longtext", "readtext": try runText(step)
        case "compress": compressionRows(Array(hexadecimal: step.field(0)))
        case "compresspattern": patternRows(Array(patternOf: step.number(0), seed: step.number(1)))
        case "hashkey": [["hash", "\(UserCommand.hash(of: step.field(0), limit: step.number(1)))"]]
        case "usercommand": try runUserCommand(step)
        case "entity": try runEntity(step)
        default: try runPlayer(step)
        }
    }

    /// Returns the row of a finished message.
    ///
    /// - Parameter bytes: The message.
    /// - Returns: The row.
    private static func row(of bytes: [UInt8]) -> [String] { ["message", "\(bytes.count)", bytes.hexadecimal] }

    /// Runs a step that writes or reads plain numbers.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows.
    /// - Throws: ``MessageError`` when a message can't be written.
    private static func runBits(_ step: ReferenceTrace.Step) throws -> [[String]] {
        if step.verb == "fillbytes" {
            var message = MessageWriter(capacity: step.number(0))
            for value in 0..<step.number(1) { message.write(UInt8(truncatingIfNeeded: value)) }
            return [["overflowed", message.failure == nil ? "0" : "1"], row(of: message.writtenBytes)]
        }
        let mode: MessageMode = step.field(0) == "1" ? .bytes : .bits
        if step.verb == "readbits" {
            return [readRow(Array(hexadecimal: step.field(1)), mode: mode, widths: step.field(2).integers)]
        }
        let pairs = step.field(1).split(separator: " ").map { $0.split(separator: ":").compactMap { Int($0) } }
        var message = MessageWriter(mode: mode)
        for pair in pairs { message.write(Int32(truncatingIfNeeded: pair[0]), width: abs(pair[1])) }
        let bytes = try message.finished()
        return [row(of: bytes), readRow(bytes, mode: mode, widths: pairs.map { $0[1] })]
    }

    /// Returns the row of the numbers in a message, up to the first that isn't there.
    ///
    /// - Parameters:
    ///   - bytes: The message.
    ///   - mode: The layout of its numbers.
    ///   - widths: The width of each, negative for a number with a sign.
    /// - Returns: The row. After `end` it has no position, because id reads on and the port doesn't.
    private static func readRow(_ bytes: [UInt8], mode: MessageMode, widths: [Int]) -> [String] {
        var reader = MessageReader(bytes, mode: mode)
        var text = ""
        for width in widths {
            guard let value = try? width < 0 ? reader.readSigned(width: -width) : reader.read(width: width) else {
                return ["read", text + "end"]
            }
            text += "\(value) "
        }
        return ["read", text, "\(reader.bitPosition)"]
    }

    /// Runs a step that writes or reads text.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows.
    /// - Throws: ``MessageError`` when a message can't be written.
    private static func runText(_ step: ReferenceTrace.Step) throws -> [[String]] {
        var message = MessageWriter()
        switch step.verb {
        case "writetext":
            message.write(step.field(0))
            message.write(step.field(0), limit: .big)
            return [row(of: try message.finished())]
        case "longtext":
            let text = String(repeating: "a", count: step.number(0))
            let fits = message.write(text)
            let size = message.count
            let fitsBig = message.write(text, limit: .big)
            let sizes = [size, message.count]
            message.write(bytes: text.gameBytes + [0])
            var reader = MessageReader(message.writtenBytes)
            let lengths = [reader.readText(), reader.readText(limit: .big), reader.readText()].map(\.gameBytes.count)
            let complaints =
                (fits ? "" : "MSG_WriteString: MAX_STRING_CHARS") + (fitsBig ? "" : "MSG_WriteString: BIG_INFO_STRING")
            let row = ["sizes"] + (sizes + lengths).map(String.init)
            return complaints.isEmpty ? [row] : [row, ["print", complaints]]
        default:
            let start = MessageReader(Array(hexadecimal: step.field(0)), mode: .bytes)
            var (text, bigText, lines) = (start, start, start)
            return [
                ["text", text.readText()], ["bigtext", bigText.readText(limit: .big)],
                ["line", lines.readLine()], ["line", lines.readLine()],
            ]
        }
    }

    /// Returns the rows of bytes compressed and expanded again.
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The rows.
    private static func compressionRows(_ bytes: [UInt8]) -> [[String]] {
        let compressed = AdaptiveCompression.compress(bytes)
        return [row(of: compressed), row(of: AdaptiveCompression.expand(compressed, limit: MessageWriter.maximumSize))]
    }

    /// Returns the row of a long body compressed, after checking that it expands again.
    ///
    /// - Parameter bytes: The body.
    /// - Returns: The row, or none when the body comes back changed.
    private static func patternRows(_ bytes: [UInt8]) -> [[String]] {
        let compressed = AdaptiveCompression.compress(bytes)
        guard AdaptiveCompression.expand(compressed, limit: bytes.count) == bytes else { return [] }
        return [["compressed", "\(compressed.count)", compressed.checksum]]
    }

    /// Runs a step about the change between two commands.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows.
    /// - Throws: An error when the port can't write the message or read it back.
    private static func runUserCommand(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let key = Int32(truncatingIfNeeded: step.number(0))
        let previous = UserCommand(captured: step.field(1).integers)
        var message = MessageWriter()
        message.write(UserCommand(captured: step.field(2).integers), from: previous, key: key)
        let bytes = try message.finished()
        var reader = MessageReader(bytes)
        let command = try reader.readUserCommand(from: previous, key: key)
        return [row(of: bytes), ["read", command.captured, "\(reader.bitPosition)"]]
    }

    /// Runs a step about the change between two states of an entity.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, with the error when id stops.
    /// - Throws: An error when the port can't read its message back.
    private static func runEntity(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let layout = StructureLayout.entity
        let previous = StructureLayout.state(step.field(2), layout: layout, empty: EntityState())
        let entity = StructureLayout.state(step.field(3), layout: layout, empty: EntityState())
        var message = MessageWriter()
        if step.field(1) == "1" {
            message.writeRemoval(ofEntity: previous.number)
        } else {
            message.write(entity, from: previous, isForced: step.field(0) == "1")
        }
        if let failure = message.failure { return [["fatal", "MSG_WriteDeltaEntity: \(failure)"]] }
        let bytes = try message.finished()
        guard !bytes.isEmpty else { return [row(of: bytes)] }
        var reader = MessageReader(bytes)
        let number = try reader.readEntityNumber()
        let result = try reader.readEntity(number: number, from: previous) ?? EntityState(number: 1023)
        // A capture's list of words ends with a space.
        let words = StructureLayout.text(of: result, layout: layout) + " "
        return [row(of: bytes), ["read", words, "\(reader.bitPosition)"]]
    }

    /// Runs a step about the change between two states of a player.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows.
    /// - Throws: An error when the port can't write the message or read it back.
    private static func runPlayer(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let layout = StructureLayout.player
        let previous = StructureLayout.state(step.field(0), layout: layout, empty: PlayerState())
        var message = MessageWriter()
        message.write(StructureLayout.state(step.field(1), layout: layout, empty: PlayerState()), from: previous)
        let bytes = try message.finished()
        var reader = MessageReader(bytes)
        let words = StructureLayout.text(of: try reader.readPlayer(from: previous), layout: layout)
        return [row(of: bytes), ["read", words + (words.isEmpty ? "" : " "), "\(reader.bitPosition)"]]
    }
}

extension UserCommand {
    /// Creates a command from a capture's nine numbers.
    ///
    /// - Parameter numbers: The time, the three angles, the buttons, the weapon and the three speeds.
    init(captured numbers: [Int]) {
        self.init()
        serverTime = Int32(truncatingIfNeeded: numbers[0])
        angles = SIMD3(
            Int32(truncatingIfNeeded: numbers[1]), Int32(truncatingIfNeeded: numbers[2]),
            Int32(truncatingIfNeeded: numbers[3]))
        buttons = Int32(truncatingIfNeeded: numbers[4])
        weapon = UInt8(truncatingIfNeeded: numbers[5])
        forward = Int8(truncatingIfNeeded: numbers[6])
        right = Int8(truncatingIfNeeded: numbers[7])
        up = Int8(truncatingIfNeeded: numbers[8])
    }

    /// The command as a capture's nine numbers.
    var captured: String {
        "\(serverTime) \(angles.x) \(angles.y) \(angles.z) \(buttons) \(weapon) \(forward) \(right) \(up)"
    }
}
