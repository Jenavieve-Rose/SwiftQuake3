// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The calls for the console: printing, variables, command words and the clocks (`SV_GameSystemCalls`).
extension GameBridge {
    /// The size of a game variable's copy of the value, with its zero byte (`MAX_CVAR_VALUE_STRING`, `q_shared.h`).
    static let variableValueCapacity = 256

    /// Carries out a call for the console.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports.
    func performConsoleCall(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .print: print(try arguments.string(0, in: memory))
        case .error: throw EngineError.drop(try arguments.string(0, in: memory))
        case .milliseconds: return milliseconds()
        case .registerVariable: try registerVariable(arguments, in: &memory)
        case .updateVariable: try updateVariable(at: try arguments.address(0, in: memory), in: &memory)
        case .setVariable: try setVariable(try arguments.string(0, in: memory), to: try arguments.string(1, in: memory))
        case .variableInteger: return variableInteger(try arguments.string(0, in: memory))
        case .variableText:
            let value = variableText(try arguments.string(0, in: memory))
            try memory.writeString(
                value, at: try arguments.address(1, in: memory), capacity: arguments.count(2, in: memory))
        case .argumentCount: return Int32(argumentCount)
        case .argument:
            let word = argument(Int(arguments.integer(0, in: memory)))
            try memory.writeString(
                word, at: try arguments.address(1, in: memory), capacity: arguments.count(2, in: memory))
        case .consoleCommand:
            guard let timing = ConsoleCommand.Timing(rawValue: arguments.integer(0, in: memory)) else {
                throw EngineError.fatal("Cbuf_ExecuteText: bad exec_when")
            }
            executeConsoleText(try arguments.string(1, in: memory), timing: timing)
        case .realTime: return try writeRealTime(at: arguments.optionalAddress(0, in: memory), in: &memory)
        case .snapVector:
            let address = try arguments.address(0, in: memory)
            let vector = try memory.vector(at: address)
            try memory.writeVector(vector.rounded(.toNearestOrEven), at: address)
        default: break
        }
        return 0
    }

    /// Creates a variable and fills the module's copy of it (`Cvar_Register`, `cvar.c`).
    ///
    /// - Parameters:
    ///   - arguments: The copy, which may be missing, the name, the default value and the flags.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` when there is no room for
    ///   the variable or its value is too long for the copy.
    private func registerVariable(_ arguments: SystemCallArguments, in memory: inout VMMemory) throws {
        let flags = ConsoleVariableFlags(rawValue: UInt32(bitPattern: arguments.integer(3, in: memory)))
        let handle = try variables.register(
            try arguments.string(1, in: memory), defaultValue: try arguments.string(2, in: memory), flags: flags)
        printNotices()
        guard let copy = arguments.optionalAddress(0, in: memory) else { return }
        try memory.withSpan(at: copy, count: 8) { _ in }
        memory.writeInt32(Int32(handle.rawValue), at: copy.rawValue)
        memory.writeInt32(-1, at: copy.rawValue &+ 4)
        try updateVariable(at: copy, in: &memory)
    }

    /// Copies a variable into the module's copy, when it changed since the copy was made (`Cvar_Update`, `cvar.c`).
    ///
    /// The copy (`vmCvar_t`) has the handle, the change count, the value as a float and as an integer, and 256
    /// bytes of text.
    ///
    /// - Parameters:
    ///   - copy: The copy's address.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError.drop` when the handle is
    ///   out of range or the value is too long.
    private func updateVariable(at copy: VMAddress, in memory: inout VMMemory) throws {
        try memory.withSpan(at: copy, count: 16 + Self.variableValueCapacity) { _ in }
        var variable = GameVariable(handle: Int(UInt32(bitPattern: memory.readInt32(at: copy.rawValue))))
        variable.modificationCount = memory.readInt32(at: copy.rawValue &+ 4)
        let before = variable.modificationCount
        try update(&variable)
        guard variable.modificationCount != before else { return }
        memory.writeInt32(variable.modificationCount, at: copy.rawValue &+ 4)
        memory.writeInt32(Int32(bitPattern: variable.value.bitPattern), at: copy.rawValue &+ 8)
        memory.writeInt32(variable.integer, at: copy.rawValue &+ 12)
        try memory.writeString(variable.text, at: copy.advanced(by: 16), capacity: Self.variableValueCapacity)
    }

    /// Writes the local date and time (`Com_RealTime`, `common.c`).
    ///
    /// The fields are those of C's `struct tm`: second, minute, hour, day of the month, month from 0, year from
    /// 1900, day of the week from Sunday, day of the year from 0, and whether summer time is on.
    ///
    /// - Parameters:
    ///   - address: Where the nine fields go, or `nil` for none.
    ///   - memory: The module's memory.
    /// - Returns: The seconds since the start of 1970, cut to 32 bits.
    /// - Throws: `VMError.Reason` when the fields aren't all in the memory.
    private func writeRealTime(at address: VMAddress?, in memory: inout VMMemory) throws -> Int32 {
        let (seconds, date) = realTime()
        guard let address else { return seconds }
        let fields = date.fields
        try memory.withSpan(at: address, count: 4 * fields.count) { _ in }
        for (index, field) in fields.enumerated() {
            memory.writeInt32(field, at: address.rawValue &+ 4 &* Int32(index))
        }
        return seconds
    }
}

extension Vector3 {
    /// Returns the vector with each component rounded to a whole number by a rule.
    ///
    /// - Parameter rule: How to round. id's engine rounds halves to the even number (`Sys_SnapVector`).
    /// - Returns: The rounded vector.
    fileprivate func rounded(_ rule: FloatingPointRoundingRule) -> Vector3 {
        Vector3(x.rounded(rule), y.rounded(rule), z.rounded(rule))
    }
}
