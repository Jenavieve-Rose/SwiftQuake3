// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

/// The system calls that the cgame and the user interface share: variables, the command's words and files
/// (`cl_cgame.c`, `cl_ui.c`).
extension GameClient {
    /// The room for a variable's value in a module's copy (`MAX_CVAR_VALUE_STRING`).
    static let variableValueCapacity = 256

    /// Creates a variable and fills the module's copy of it (`Cvar_Register`, `cvar.c`).
    ///
    /// The copy is a `vmCvar_t`: the handle, the modification count, the value as a float and as an integer, and the
    /// text in 256 bytes.
    ///
    /// - Parameters:
    ///   - copy: The copy's address, or `nil` to only create the variable.
    ///   - name: The variable's name.
    ///   - value: Its default value.
    ///   - flags: Its flags.
    ///   - memory: The module's memory.
    /// - Throws: `EngineError` when the variable can't be made; `VMError.Reason` when the copy is outside the memory.
    func registerVariable(
        at copy: VMAddress?, name: String, defaultValue value: String, flags: Int32, in memory: inout VMMemory
    ) throws {
        let flags = ConsoleVariableFlags(rawValue: UInt32(bitPattern: flags))
        let handle = try variables.register(name, defaultValue: value, flags: flags)
        shell.printVariableNotices()
        guard let copy else { return }
        try memory.withSpan(at: copy, count: 8) { _ in }
        memory.writeInt32(Int32(handle.rawValue), at: copy.rawValue)
        memory.writeInt32(-1, at: copy.rawValue &+ 4)
        try updateVariable(at: copy, in: &memory)
    }

    /// Brings a module's copy of a variable up to date, when the variable changed since (`Cvar_Update`, `cvar.c`).
    ///
    /// - Parameters:
    ///   - copy: The copy's address.
    ///   - memory: The module's memory.
    /// - Throws: `EngineError.drop(_:)` when the handle is out of range or the value is too long for the copy;
    ///   `VMError.Reason` when the copy is outside the memory.
    func updateVariable(at copy: VMAddress, in memory: inout VMMemory) throws {
        try memory.withSpan(at: copy, count: 16 + Self.variableValueCapacity) { _ in }
        let handle = Int(memory.readInt32(at: copy.rawValue))
        guard handle >= 0, handle < variables.slotCount else {
            throw EngineError.drop("Cvar_Update: handle out of range")
        }
        guard let current = variables[ConsoleVariableHandle(rawValue: handle)],
            Int32(truncatingIfNeeded: current.modificationCount) != memory.readInt32(at: copy.rawValue &+ 4)
        else { return }
        let length = current.value.gameBytes.count
        guard length + 1 <= Self.variableValueCapacity else {
            throw EngineError.drop("Cvar_Update: src \(current.value) length \(length) exceeds MAX_CVAR_VALUE_STRING")
        }
        memory.writeInt32(Int32(truncatingIfNeeded: current.modificationCount), at: copy.rawValue &+ 4)
        memory.writeInt32(Int32(bitPattern: current.number.bitPattern), at: copy.rawValue &+ 8)
        memory.writeInt32(current.integer, at: copy.rawValue &+ 12)
        try memory.writeString(current.value, at: copy.advanced(by: 16), capacity: Self.variableValueCapacity)
    }

    /// Sets a variable for a module (`Cvar_Set`, `cvar.c`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariable(_ name: String, to value: String) throws(EngineError) {
        try variables.set(name, to: value)
        shell.printVariableNotices()
    }

    /// Returns a word of the command being run, or nothing past the last (`Cmd_Argv`, `cmd.c`).
    ///
    /// - Parameter index: The word's index; 0 is the command.
    /// - Returns: The word.
    func argument(_ index: Int32) -> String {
        index >= 0 && Int(index) < arguments.count ? arguments[Int(index)] : ""
    }

    /// Opens a file for a module (`FS_FOpenFileByMode`, `files.c`).
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - destination: Where the handle goes, or `nil` to only ask a file's length.
    ///   - mode: The mode's number.
    ///   - memory: The module's memory.
    /// - Returns: The file's length when it is read, 0 when it is written, -1 when it can't be opened.
    /// - Throws: `EngineError` for a bad mode; `VMError.Reason` when the handle's place is outside the memory.
    func openFile(_ path: String, at destination: VMAddress?, mode: Int32, in memory: inout VMMemory) throws -> Int32 {
        guard let mode = GameFileMode(rawValue: mode) else { throw EngineError.fatal("FSH_FOpenFile: bad mode") }
        if let destination { try memory.withSpan(at: destination, count: 4) { _ in } }
        let opened = try files.open(path, for: mode)
        guard let destination else {
            if let opened { files.close(opened.handle) }
            return opened.map { Int32(truncatingIfNeeded: $0.length) } ?? -1
        }
        memory.writeInt32(opened?.handle.rawValue ?? 0, at: destination.rawValue)
        guard let opened else { return -1 }
        return mode == .reading ? Int32(truncatingIfNeeded: opened.length) : 0
    }

    /// Reads from a file into a module's memory (`FS_Read2`, `files.c`).
    ///
    /// - Parameters:
    ///   - count: The number of bytes wanted.
    ///   - handle: The file's handle.
    ///   - buffer: Where the bytes go.
    ///   - memory: The module's memory.
    /// - Throws: `EngineError` for a bad handle; `VMError.Reason` when the buffer is outside the memory.
    func readFile(_ count: Int, from handle: Int32, into buffer: VMAddress, in memory: inout VMMemory) throws {
        let bytes = try files.read(upTo: count, from: GameFileHandle(rawValue: handle))
        try memory.writeBytes(bytes, at: buffer)
    }

    /// Writes from a module's memory to a file (`FS_Write`, `files.c`).
    ///
    /// - Parameters:
    ///   - count: The number of bytes.
    ///   - buffer: Where they are.
    ///   - handle: The file's handle.
    ///   - memory: The module's memory.
    /// - Throws: `EngineError` for a bad handle; `VMError.Reason` when the bytes are outside the memory.
    func writeFile(_ count: Int, from buffer: VMAddress, to handle: Int32, in memory: borrowing VMMemory) throws {
        let bytes = try memory.readBytes(at: buffer, count: max(count, 0))
        try files.write(bytes, to: GameFileHandle(rawValue: handle))
    }

    /// Moves in a file (`FS_Seek`, `files.c`).
    ///
    /// - Parameters:
    ///   - handle: The file's handle.
    ///   - offset: The offset.
    ///   - origin: The origin's number: 0 the current place, 1 the end, 2 the start.
    /// - Returns: The new place, or -1.
    /// - Throws: `EngineError` for a bad origin or handle.
    func seekFile(_ handle: Int32, to offset: Int, from origin: Int32) throws -> Int32 {
        guard let origin = GameFileOrigin(rawValue: origin) else { throw EngineError.fatal("Bad origin in FS_Seek\n") }
        let position = try files.seek(GameFileHandle(rawValue: handle), to: offset, from: origin)
        return Int32(truncatingIfNeeded: position)
    }

    /// Fills a module's `qtime_t` with the local date and time (`Com_RealTime`, `common.c`).
    ///
    /// - Parameters:
    ///   - address: The date's address, or `nil` to only give the seconds.
    ///   - memory: The module's memory.
    /// - Returns: The seconds since the start of 1970, cut to 32 bits.
    /// - Throws: `VMError.Reason` when the date is outside the memory.
    func writeRealTime(at address: VMAddress?, in memory: inout VMMemory) throws -> Int32 {
        let date = Date()
        let seconds = Int32(truncatingIfNeeded: Int64(date.timeIntervalSince1970.rounded(.down)))
        guard let address else { return seconds }
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.second, .minute, .hour, .day, .month, .year, .weekday], from: date)
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let fields = [
            parts.second ?? 0, parts.minute ?? 0, parts.hour ?? 0, parts.day ?? 1, (parts.month ?? 1) - 1,
            (parts.year ?? 1900) - 1900, (parts.weekday ?? 1) - 1, dayOfYear - 1,
            calendar.timeZone.isDaylightSavingTime(for: date) ? 1 : 0,
        ]
        for (index, field) in fields.enumerated() {
            try memory.writeBytes(
                Int32(truncatingIfNeeded: field).littleEndianBytes, at: address.advanced(by: 4 * index))
        }
        return seconds
    }
}

extension Int32 {
    /// The number's four bytes, the lowest first.
    var littleEndianBytes: [UInt8] {
        let bits = UInt32(bitPattern: self)
        return [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
    }
}
