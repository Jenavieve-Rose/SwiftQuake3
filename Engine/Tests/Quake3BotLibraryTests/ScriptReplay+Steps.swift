// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

extension ScriptReplay {
    /// Runs the ops of a `pcsteps` step on a source loaded from a file (`RunSourceOp`, `bots_script.c`).
    ///
    /// - Parameter step: The step: the file's path, then one op for each field.
    mutating func runSourceSteps(_ step: ReferenceTrace.Step) {
        let loaded = precompiler.loadSource(step.field(0))
        write("source", Self.flag(loaded != nil))
        guard var source = loaded else { return }
        for op in step.fields.dropFirst() {
            var token = ScriptToken()
            let result: Bool
            if let text = Self.argument(of: op, after: "expect=") {
                result = source.expectToken(text)
            } else if let kind = Self.argument(of: op, after: "type=") {
                let (type, subtype) = Self.kind(kind)
                result = source.expectToken(of: type, subtype: subtype, into: &token)
            } else if op == "any" {
                result = source.expectAnyToken(into: &token)
            } else if let text = Self.argument(of: op, after: "check=") {
                result = source.checkToken(text)
            } else if let kind = Self.argument(of: op, after: "checktype=") {
                let (type, subtype) = Self.kind(kind)
                result = source.checkToken(of: type, subtype: subtype, into: &token)
            } else if let text = Self.argument(of: op, after: "skip=") {
                result = source.skip(until: text)
            } else if op == "unread" {
                source.unreadLastToken()
                result = true
            } else {
                result = source.readToken(into: &token)
            }
            report(source.takeMessages())
            write("op", Self.flag(result))
            writeToken(result, token)
        }
    }

    /// Runs the ops of a `pssteps` step on a script in memory (`RunScriptOp`, `bots_script.c`).
    ///
    /// - Parameter step: The step: the script's flags, its text, then one op for each field.
    mutating func runScriptSteps(_ step: ReferenceTrace.Step) {
        var script = ScriptLexer(memory: step.field(1).gameBytes, name: "memory")
        script.flags = ScriptFlags(rawValue: Int32(step.number(0)))
        for op in step.fields.dropFirst(2) {
            var token = ScriptToken()
            let result: Bool
            if let text = Self.argument(of: op, after: "expect=") {
                result = script.expectToken(text)
            } else if let kind = Self.argument(of: op, after: "type=") {
                let (type, subtype) = Self.kind(kind)
                result = script.expectToken(of: type, subtype: subtype, into: &token)
            } else if op == "any" {
                result = script.expectAnyToken(into: &token)
            } else if let text = Self.argument(of: op, after: "check=") {
                result = script.checkToken(text)
            } else if let kind = Self.argument(of: op, after: "checktype=") {
                let (type, subtype) = Self.kind(kind)
                result = script.checkToken(of: type, subtype: subtype, into: &token)
            } else if let text = Self.argument(of: op, after: "skip=") {
                result = script.skip(until: text)
            } else if let text = Self.argument(of: op, after: "skipto=") {
                result = script.skip(to: text)
            } else if op == "unread" {
                script.unreadLastToken()
                result = true
            } else if op == "int" {
                let value = script.readSignedInteger()
                report(script.takeMessages())
                write("op", String(value))
                continue
            } else if op == "float" {
                let value = script.readSignedFloat()
                report(script.takeMessages())
                write("op", Self.bits(of: value))
                continue
            } else {
                result = script.readToken(into: &token)
            }
            report(script.takeMessages())
            write("op", Self.flag(result))
            writeToken(result, token)
        }
    }

    /// Reads the test structure from a source `count` times, writing each value (`ReadStructures`).
    ///
    /// - Parameters:
    ///   - source: The source, or `nil` if it couldn't be loaded.
    ///   - count: How many structures to read, whether or not a read fails.
    mutating func readStructures(_ source: PrecompilerSource?, count: Int) {
        write("source", Self.flag(source != nil))
        guard var source else { return }
        for _ in 0..<count {
            var value = CaptureStructure()
            let isRead = source.readStructure(CaptureStructure.definition, into: &value)
            report(source.takeMessages())
            let vector = [value.vector.x, value.vector.y, value.vector.z]
            write(
                "struct", Self.flag(isRead), value.name, String(value.number),
                String(UInt32(bitPattern: value.unsignedNumber)), String(value.bounded),
                String(Int8(bitPattern: value.letter)), String(value.byte),
                value.speed.bitPattern.eightHexadecimalDigits, value.limit.bitPattern.eightHexadecimalDigits,
                vector.map(\.bitPattern.eightHexadecimalDigits).joined(separator: " "), String(value.list[0]),
                String(value.list[1]), String(value.list[2]), String(value.list[3]), String(value.inner.a),
                value.inner.b.bitPattern.eightHexadecimalDigits, value.inner.s)
        }
    }

    /// Returns what follows a prefix in an op, or `nil` if the op doesn't start with it.
    ///
    /// - Parameters:
    ///   - op: The op, such as `expect={`.
    ///   - prefix: The op's name and its `=`.
    /// - Returns: The op's argument.
    private static func argument(of op: String, after prefix: String) -> String? {
        op.hasPrefix(prefix) ? String(op.dropFirst(prefix.count)) : nil
    }

    /// Returns the kind and subtype an op's `KIND,SUBTYPE` argument names (`TypeOf`).
    ///
    /// - Parameter text: The argument, such as `3,4104`.
    /// - Returns: The kind (``ScriptTokenKind/none`` for an unknown number) and the subtype.
    private static func kind(_ text: String) -> (ScriptTokenKind, Int32) {
        let parts = text.split(separator: ",")
        let kind = ScriptTokenKind(rawValue: parts.first.flatMap { Int32($0) } ?? 0) ?? .none
        return (kind, parts.count > 1 ? Int32(parts[1]) ?? 0 : 0)
    }
}

/// The structure `bots_script.c` reads (`sq3_outer_t`): a field of every kind the structure reader knows.
///
/// Its fields and their bounds are those of the capture's `outerFields`, so a read of the same text gives the same
/// values and messages in both.
///
/// ```swift
/// var value = CaptureStructure()
/// _ = source.readStructure(CaptureStructure.definition, into: &value)
/// ```
struct CaptureStructure {
    /// The structure inside the outer one (`sq3_inner_t`).
    struct Inner {
        /// A whole number (`a`, `FT_INT`).
        var a: Int32 = 0

        /// A floating-point number (`b`, `FT_FLOAT`).
        var b: Float = 0

        /// A string (`s`, `FT_STRING`).
        var s = ""

        /// The fields of ``Inner``, as `innerFields`.
        static let definition = StructureDefinition<Inner>(fields: [
            .integer("a", \.a), .float("b", \.b), .string("s", \.s),
        ])
    }

    /// A string (`name`).
    var name = ""

    /// A whole number (`number`).
    var number: Int32 = 0

    /// A whole number that may not be negative (`unsigned`, `FT_UNSIGNED`), kept as C's bits.
    var unsignedNumber: Int32 = 0

    /// A whole number between -10.5 and 20.25 (`bounded`, `FT_BOUNDED`).
    var bounded: Int32 = 0

    /// A signed character (`letter`, `FT_CHAR`), kept as its byte.
    var letter: UInt8 = 0

    /// An unsigned character (`byte`).
    var byte: UInt8 = 0

    /// A floating-point number (`speed`).
    var speed: Float = 0

    /// A floating-point number between -1.5 and 2.5 (`limit`).
    var limit: Float = 0

    /// Three floating-point numbers in braces (`vector`, `FT_ARRAY`).
    var vector = SIMD3<Float>()

    /// Four whole numbers in braces (`list`).
    var list = [Int32](repeating: 0, count: 4)

    /// A structure in braces (`inner`, `FT_STRUCT`).
    var inner = Inner()

    /// The fields of the structure, as `outerFields`.
    static let definition = StructureDefinition<CaptureStructure>(fields: [
        .string("name", \.name), .integer("number", \.number), .integer("unsigned", \.unsignedNumber, isUnsigned: true),
        .integer("bounded", \.bounded, bounds: (-10.5, 20.25)), .character("letter", \.letter),
        .character("byte", \.byte, isUnsigned: true), .float("speed", \.speed),
        .float("limit", \.limit, bounds: (-1.5, 2.5)), .vector("vector", \.vector), .integers("list", \.list, count: 4),
        .structure("inner", \.inner, definition: Inner.definition),
    ])
}
