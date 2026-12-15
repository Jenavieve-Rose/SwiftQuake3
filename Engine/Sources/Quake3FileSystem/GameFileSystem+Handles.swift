// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation
import Synchronization

/// Files opened by number, which is how the bytecode modules and the bot library use them (`files.c`).
///
/// Engine code that wants a whole file uses ``contents(of:)`` instead.
extension GameFileSystem {
    /// The number of handles there are, 0 among them, which is never given out (`MAX_FILE_HANDLES`, `qcommon.h`).
    public static let handleCapacity = 64

    /// Opens a file (`FS_FOpenFileByMode`).
    ///
    /// ```swift
    /// guard let file = try files.open("scripts/arenas.txt", for: .reading) else { return }
    /// let text = try files.read(upTo: file.length, from: file.handle)
    /// ```
    ///
    /// - Parameters:
    ///   - path: The file's path. Files are read from the search path and written below the running game's saved
    ///     folder, whose missing folders are created.
    ///   - mode: What to open it for.
    /// - Returns: The handle and, for reading, the size in bytes; or `nil` when there is no such file or the
    ///   path is not allowed.
    /// - Throws: `EngineError.drop(_:)` when all handles are in use or the file is in a damaged archive.
    public func open(
        _ path: String, for mode: GameFileMode
    ) throws(EngineError) -> (handle: GameFileHandle, length: Int)? {
        try state.withLock { state throws(EngineError) in
            let numbers = (1..<Int32(Self.handleCapacity)).lazy.map { GameFileHandle(rawValue: $0) }
            guard let handle = numbers.first(where: { state.openFiles[$0] == nil }) else {
                throw .drop("FS_HandleForFile: none free")
            }
            let file = mode == .reading ? try state.openForReading(path) : state.openForWriting(path, mode: mode)
            guard let file else { return nil }
            state.openFiles[handle] = file
            return (handle, file.length)
        }
    }

    /// Opens a file for reading that a restart leaves open (`FS_FOpenFileRead` called by itself).
    ///
    /// `CL_PlayDemo_f` opens a demo this way, so the demo goes on playing when its game state restarts the files.
    ///
    /// ```swift
    /// guard let demo = try files.openKeptAcrossRestarts("demos/four.dm_68") else { return }
    /// ```
    ///
    /// - Parameter path: The file's path in the search path.
    /// - Returns: The handle and the size in bytes, or `nil` when there is no such file.
    /// - Throws: `EngineError.drop(_:)` when all handles are in use or the file is in a damaged archive.
    public func openKeptAcrossRestarts(_ path: String) throws(EngineError) -> (handle: GameFileHandle, length: Int)? {
        try state.withLock { state throws(EngineError) in
            let numbers = (1..<Int32(Self.handleCapacity)).lazy.map { GameFileHandle(rawValue: $0) }
            guard let handle = numbers.first(where: { state.openFiles[$0] == nil }) else {
                throw .drop("FS_HandleForFile: none free")
            }
            guard var file = try state.openForReading(path) else { return nil }
            file.isKeptOnRestart = true
            state.openFiles[handle] = file
            return (handle, file.length)
        }
    }

    /// Reads the next bytes of a file (`FS_Read`).
    ///
    /// - Parameters:
    ///   - count: The most bytes to read. Zero or less reads nothing.
    ///   - handle: The file. 0 reads nothing.
    /// - Returns: The bytes, fewer than `count` at the end of the file.
    /// - Throws: `EngineError.drop(_:)` when the handle isn't open or the file is in a damaged archive.
    public func read(upTo count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8] {
        if handle.rawValue == 0 { return [] }
        return try withFile(handle) { file throws(EngineError) in
            do { return try file.read(upTo: count) } catch { throw .drop("\(error)") }
        }
    }

    /// Writes bytes to a file (`FS_Write`).
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - handle: The file. 0 writes nothing.
    /// - Returns: The number of bytes written, 0 when the disk refused or the file was opened for reading.
    /// - Throws: `EngineError.drop(_:)` when the handle isn't open or the file is in an archive.
    @discardableResult
    public func write(_ bytes: [UInt8], to handle: GameFileHandle) throws(EngineError) -> Int {
        if handle.rawValue == 0 { return 0 }
        return try withFile(handle) { file throws(EngineError) in try file.write(bytes) }
    }

    /// Moves to another position in a file (`FS_Seek`).
    ///
    /// In an archive the position always counts from the start, whatever the origin, as in id's code.
    ///
    /// - Parameters:
    ///   - handle: The file.
    ///   - offset: The distance in bytes from `origin`.
    ///   - origin: The point to count from.
    /// - Returns: What id's code returns to the modules: 0 or, on failure, -1 for a loose file, and the new
    ///   position for a file in an archive.
    /// - Throws: `EngineError.drop(_:)` when the handle isn't open or the file is in a damaged archive.
    @discardableResult
    public func seek(
        _ handle: GameFileHandle, to offset: Int, from origin: GameFileOrigin
    ) throws(EngineError) -> Int {
        try withFile(handle) { file throws(EngineError) in
            do { return try file.seek(to: offset, from: origin) } catch { throw .drop("\(error)") }
        }
    }

    /// Returns the position in a file (`FS_FTell`).
    ///
    /// - Parameter handle: The file.
    /// - Returns: The distance in bytes from the start of the file to the next byte.
    /// - Throws: `EngineError.drop(_:)` when the handle isn't open.
    public func position(in handle: GameFileHandle) throws(EngineError) -> Int {
        try withFile(handle) { file throws(EngineError) in file.position }
    }

    /// Closes a file (`FS_FCloseFile`).
    ///
    /// Its number can be given out again.
    ///
    /// - Parameter handle: The file. Nothing happens when it isn't open.
    public func close(_ handle: GameFileHandle) {
        state.withLock { _ = $0.openFiles.removeValue(forKey: handle) }
    }

    /// Runs a closure on an open file.
    ///
    /// - Parameters:
    ///   - handle: The file.
    ///   - body: The closure, which may change the file it is given.
    /// - Returns: What `body` returns.
    /// - Throws: `EngineError.drop(_:)` when the handle isn't open, and what `body` throws.
    private func withFile<Result: Sendable>(
        _ handle: GameFileHandle, _ body: (inout OpenGameFile) throws(EngineError) -> Result
    ) throws(EngineError) -> Result {
        try state.withLock { state throws(EngineError) in
            guard var file = state.openFiles[handle] else { throw .drop("FS_FileForHandle: NULL") }
            defer { state.openFiles[handle] = file }
            return try body(&file)
        }
    }
}

extension FileSystemState {
    /// Opens a file from the search path.
    ///
    /// - Parameter text: The file's path.
    /// - Returns: The file, or `nil` when there is none.
    /// - Throws: `EngineError.drop(_:)` when the file is in a damaged archive.
    fileprivate mutating func openForReading(_ text: String) throws(EngineError) -> OpenGameFile? {
        guard let path = GameFilePath(text), let location = locate(path) else { return nil }
        switch location {
        case .archive(let archive, let entry):
            do {
                let reader = try ZipEntryReader(of: entry, in: archive.file)
                return OpenGameFile(
                    name: path.text, length: entry.size, mode: .reading, source: .archive(archive, reader))
            } catch {
                throw .drop("\(error)")
            }
        case .loose(let url):
            guard let handle = try? FileHandle(forReadingFrom: url), let length = try? handle.seekToEnd(),
                (try? handle.seek(toOffset: 0)) != nil
            else { return nil }
            return OpenGameFile(
                name: path.text, length: Int(clamping: length), mode: .reading, source: .loose(handle))
        }
    }

    /// Opens a saved file, which is created when it isn't there (`FS_FOpenFileWrite`, `FS_FOpenFileAppend`).
    ///
    /// - Parameters:
    ///   - path: The file's path below the running game's folder.
    ///   - mode: How to write.
    /// - Returns: The file, or `nil` when the path is not allowed or the disk refused.
    fileprivate mutating func openForWriting(_ path: String, mode: GameFileMode) -> OpenGameFile? {
        guard let url = prepareToSave(at: path) else { return nil }
        if mode == .writing || !url.isFile {
            guard (try? Data().write(to: url)) != nil else { return nil }
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return nil }
        return OpenGameFile(name: path, length: 0, mode: mode, source: .loose(handle))
    }
}
