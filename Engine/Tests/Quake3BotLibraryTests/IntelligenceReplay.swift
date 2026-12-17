// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The port's characters, fuzzy weights and genetic selection, run by the steps of a capture and written as the
/// rows `Reference/id/bots_weights.c` writes for id's (`be_ai_char.c`, `be_ai_weight.c`, `be_ai_gen.c`).
///
/// Each verb calls the library's function that stands for the id function the capture's verb calls. What the
/// library prints becomes a `print` row before the next row and at the end of each step, with id's prefixes, as the
/// harness's `FlushPrints` does. Weight configurations are kept in sixteen slots, as the harness keeps them. The
/// weight verbs are in `IntelligenceReplay+Weights.swift`.
///
/// ```swift
/// var replay = IntelligenceReplay(files: files)
/// for step in trace.steps where step.verb != "mount" { #expect(replay.run(step) == step.rows) }
/// ```
struct IntelligenceReplay {
    /// The library under test.
    var library: BotLibrary

    /// The world the library prints to.
    let world = RecordingBotImport()

    /// How many of the world's prints are already in a row.
    var reportedCount = 0

    /// The harness's slots of weight configurations, `nil` where a slot is empty.
    var slots = [WeightConfigurationHandle?](repeating: nil, count: 16)

    /// The rows of the step being run.
    var rows: [[String]] = []

    /// Creates a replay whose library reads from some game files.
    ///
    /// - Parameter files: The game files.
    init(files: GameFileSystem) {
        library = BotLibrary(files: files)
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        rows = []
        switch step.verb {
        case "botrandom": library.random = WindowsRandom(seed: UInt32(step.field(0)) ?? 0)
        case "botvar": library.setVariable(step.field(0), to: step.field(1))
        default:
            if !runCharacterStep(step) && !runGeneticStep(step) { runWeightStep(step) }
        }
        flush()
        return rows
    }

    /// Runs a step that reaches the characters.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the characters; otherwise, `false`.
    private mutating func runCharacterStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "character", "charload":
            let handle = library.loadCharacter(step.field(0), skill: Self.float(step.field(1)), world: world)
            write("handle", String(handle))
            if step.verb == "character" && handle != 0 { writeCharacteristics(handle) }
        case "charget": writeCharacteristics(Self.integer(step.field(0)))
        case "charbound":
            let (handle, index) = (Self.integer(step.field(0)), Self.integer(step.field(1)))
            let bounded = library.boundedCharacteristicFloat(
                handle, index, minimum: Self.float(step.field(2)), maximum: Self.float(step.field(3)), world: world)
            write("bfloat", bounded.bitPattern.eightHexadecimalDigits)
            let whole = library.boundedCharacteristicInteger(
                handle, index, minimum: Self.integer(step.field(2)), maximum: Self.integer(step.field(3)),
                world: world)
            write("binteger", String(whole))
        case "chartext":
            let text = library.characteristicText(
                Self.integer(step.field(0)), Self.integer(step.field(1)), world: world)
            write("text", Self.buffer(text, size: Int(Self.integer(step.field(2)))))
        case "charfree": library.freeCharacter(Self.integer(step.field(0)), world: world)
        case "charshutdown": library.shutDownCharacters()
        default: return false
        }
        return true
    }

    /// Runs a step that reaches the genetic selection.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the genetic selection; otherwise, `false`.
    private mutating func runGeneticStep(_ step: ReferenceTrace.Step) -> Bool {
        let rankings: [Float]
        switch step.verb {
        case "genetic": rankings = step.fields.map(Self.float)
        case "geneticmany":
            rankings = Array(repeating: Self.float(step.field(1)), count: Int(Self.integer(step.field(0))))
        default: return false
        }
        let world = world
        let picked = GeneticSelection.parentsAndChild(rankings, random: &library.random) {
            world.print(.warning, $0)
        }
        write(
            "genetic", picked == nil ? "0" : "1", String(picked?.first ?? 0), String(picked?.second ?? 0),
            String(picked?.child ?? 0))
        return true
    }

    /// Writes every characteristic a handle gives: as a float's bits, as a whole number and as text, `-` when the
    /// library gives no text.
    ///
    /// - Parameter handle: The character's handle.
    mutating func writeCharacteristics(_ handle: Int32) {
        for index in 0..<Int32(BotCharacter.characteristicCount) {
            let value = library.characteristicFloat(handle, index, world: world)
            let number = library.characteristicInteger(handle, index, world: world)
            let text = library.characteristicText(handle, index, world: world)
            write(
                "characteristic", String(index), value.bitPattern.eightHexadecimalDigits, String(number),
                String(gameBytes: (text ?? "-").gameBytes.prefix(255)))
        }
    }

    /// Writes a row after what was printed so far.
    ///
    /// - Parameter fields: The row's fields.
    mutating func write(_ fields: String...) {
        flush()
        rows.append(fields)
    }

    /// Writes what the library printed since the last row as a `print` row with id's prefixes, if it printed
    /// anything (`FlushPrints`).
    mutating func flush() {
        let printed = world.prints[reportedCount...].map { $0.kind.consolePrefix + $0.text }.joined()
        reportedCount = world.prints.count
        if !printed.isEmpty { rows.append(["print", printed]) }
    }

    /// Returns what a buffer of `size` bytes, filled with `#` and ended with a zero, holds after
    /// `Characteristic_String` copied text into it, up to its first zero.
    ///
    /// ```swift
    /// IntelligenceReplay.buffer("Default", size: 4)  // "Def"
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text the library gave, or `nil` when it left the buffer alone.
    ///   - size: The size the game gave, from 1 to 256.
    /// - Returns: The buffer's text.
    static func buffer(_ text: String?, size: Int) -> String {
        var buffer = [UInt8](repeating: UInt8(ascii: "#"), count: 255) + [0]
        if let text {
            let bytes = text.gameBytes
            for index in 0..<(size - 1) { buffer[index] = index < bytes.count ? bytes[index] : 0 }
            buffer[size - 1] = 0
        }
        return String(gameBytes: buffer.prefix { $0 != 0 })
    }

    /// Returns a field as C's `atof` reads it and the harness narrows it: a double, then a float.
    ///
    /// - Parameter text: The field, a number in decimal.
    /// - Returns: The float, or 0 for a field that isn't a number.
    static func float(_ text: String) -> Float { Float(Double(text) ?? 0) }

    /// Returns a field as C's `atoi` reads it: an optional sign and the digits that follow, the rest ignored.
    ///
    /// ```swift
    /// IntelligenceReplay.integer("0.5")  // 0
    /// ```
    ///
    /// - Parameter text: The field.
    /// - Returns: The number.
    static func integer(_ text: String) -> Int32 {
        let isNegative = text.first == "-"
        let digits = (text.first == "-" || text.first == "+" ? text.dropFirst() : Substring(text)).prefix(
            while: \.isNumber)
        let value = Int32(digits) ?? 0
        return isNegative ? -value : value
    }
}
