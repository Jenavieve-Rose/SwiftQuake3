// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

/// The calls for files, which the module reaches by handle (`SV_GameSystemCalls`, `files.c`).
extension GameBridge {
    /// Carries out a call for files.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports.
    func performFileCall(
        _ call: GameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .openFile: return try openFile(arguments, in: &memory)
        case .readFile:
            let handle = GameFileHandle(rawValue: arguments.integer(2, in: memory))
            let bytes = try files.read(upTo: arguments.count(1, in: memory), from: handle)
            try memory.writeBytes(bytes, at: try arguments.address(0, in: memory))
        case .writeFile:
            let count = max(arguments.count(1, in: memory), 0)
            let bytes = try memory.readBytes(at: try arguments.address(0, in: memory), count: count)
            try files.write(bytes, to: GameFileHandle(rawValue: arguments.integer(2, in: memory)))
        case .closeFile: files.close(GameFileHandle(rawValue: arguments.integer(0, in: memory)))
        case .listFiles: return try listFiles(arguments, in: &memory)
        case .seekFile:
            guard let origin = GameFileOrigin(rawValue: arguments.integer(2, in: memory)) else {
                throw EngineError.fatal("Bad origin in FS_Seek\n")
            }
            let position = try files.seek(
                GameFileHandle(rawValue: arguments.integer(0, in: memory)), to: arguments.count(1, in: memory),
                from: origin)
            return Int32(truncatingIfNeeded: position)
        default: break
        }
        return 0
    }

    /// Opens a file for the module (`FS_FOpenFileByMode`, `files.c`).
    ///
    /// - Parameters:
    ///   - arguments: The path, where the handle goes and the mode.
    ///   - memory: The module's memory.
    /// - Returns: The file's length when it is read, 0 when it is written, and −1 when it can't be opened.
    /// - Throws: `VMError.Reason` for an address outside the memory, `EngineError.fatal` for an unknown mode and
    ///   `EngineError.drop` when every handle is in use.
    private func openFile(_ arguments: SystemCallArguments, in memory: inout VMMemory) throws -> Int32 {
        guard let mode = GameFileMode(rawValue: arguments.integer(2, in: memory)) else {
            throw EngineError.fatal("FSH_FOpenFile: bad mode")
        }
        let path = try arguments.string(0, in: memory)
        let destination = try arguments.address(1, in: memory)
        try memory.withSpan(at: destination, count: 4) { _ in }
        let opened = try files.open(path, for: mode)
        memory.writeInt32(opened?.handle.rawValue ?? 0, at: destination.rawValue)
        guard let opened else { return -1 }
        return mode == .reading ? Int32(truncatingIfNeeded: opened.length) : 0
    }

    /// Writes the names of files, or of the mods, one after the other with a zero byte after each
    /// (`FS_GetFileList`, `files.c`).
    ///
    /// The folder `$modlist` lists the mods, each followed by its description.
    ///
    /// - Parameters:
    ///   - arguments: The folder, the extension, the buffer and its size.
    ///   - memory: The module's memory.
    /// - Returns: The number of names that fit.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func listFiles(_ arguments: SystemCallArguments, in memory: inout VMMemory) throws -> Int32 {
        let folder = try arguments.string(0, in: memory)
        let buffer = try arguments.address(2, in: memory)
        let size = arguments.count(3, in: memory)
        try memory.writeBytes([0], at: buffer)
        let entries: [[String]] =
            folder.matchesIgnoringCase("$modlist")
            ? files.mods().map { [$0.folder, $0.title] }
            : files.listFiles(in: folder, extension: try arguments.string(1, in: memory)).map { [$0] }
        var list: [UInt8] = []
        var count: Int32 = 0
        for entry in entries {
            let bytes: [UInt8] = entry.flatMap { $0.gameBytes + [UInt8(0)] }
            guard list.count + bytes.count + entry.count < size else { break }
            list += bytes
            count += 1
        }
        try memory.writeBytes(list, at: buffer)
        return count
    }
}
