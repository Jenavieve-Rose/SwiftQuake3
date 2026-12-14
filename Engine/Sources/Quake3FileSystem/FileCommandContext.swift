// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation

/// A console whose commands can reach the game's files (`files.c`).
///
/// The engine's host conforms to it. ``registerFileCommands()`` adds the commands that list files, `exec` reads
/// its scripts through ``readScript(at:)``, and ``restartFileSystemIfNeeded(checksumFeed:isSafeMode:)`` follows a
/// change of `fs_game`.
///
/// ```swift
/// host.registerFileCommands()
/// host.addCommandText("exec default.cfg\n")
/// ```
public protocol FileCommandContext: CommandContext {
    /// The game's files.
    var fileSystem: GameFileSystem { get }
}

extension FileCommandContext {
    /// Adds `path`, `dir`, `fdir` and `touchFile` (`FS_Startup`).
    ///
    /// ```swift
    /// host.registerFileCommands()
    /// ```
    public mutating func registerFileCommands() {
        addCommand("path") { _, console in console.print(console.fileSystem.searchPathText) }
        addCommand("dir") { arguments, console in console.listFolder(arguments) }
        addCommand("fdir") { arguments, console in console.listMatches(arguments) }
        addCommand("touchFile") { arguments, console in console.touchFile(arguments) }
    }

    /// Returns a script's text from the game's files.
    ///
    /// A script in a damaged archive counts as missing, and the damage is reported on the console.
    ///
    /// - Parameter path: The script's path, such as `autoexec.cfg`.
    /// - Returns: The text, or `nil` when there is no such file.
    public mutating func readScript(at path: String) -> String? {
        do {
            return try fileSystem.contents(of: path).map { String(gameBytes: $0) }
        } catch {
            print("WARNING: \(error)\n")
            return nil
        }
    }

    /// Opens the files again if the game or the server's number changed (`FS_ConditionalRestart`).
    ///
    /// When the game changed, its saved configuration runs next.
    ///
    /// ```swift
    /// try host.restartFileSystemIfNeeded(checksumFeed: serverFeed)
    /// ```
    ///
    /// - Parameters:
    ///   - checksumFeed: The server's number for the running map.
    ///   - isSafeMode: A Boolean value that indicates whether the player asked to skip the saved configuration.
    /// - Returns: `true` if the files were opened again; otherwise, `false`.
    /// - Throws: `EngineError` when the new game can't run. `fs_game` has its value from before then.
    @discardableResult
    public mutating func restartFileSystemIfNeeded(
        checksumFeed: Int32, isSafeMode: Bool = false
    ) throws(EngineError) -> Bool {
        let previous = fileSystem.folders
        let isGameModified = variables["fs_game"]?.isModified == true
        guard isGameModified || checksumFeed != fileSystem.checksumFeed else { return false }
        let folders = try GameFolders(registeringIn: &variables, data: previous.data, saved: previous.saved)
        let handle = try variables.register("fs_game", defaultValue: "")
        defer {
            _ = variables.takeModification(of: handle)
            printFileNotices()
        }
        do {
            try fileSystem.restart(folders: folders, checksumFeed: checksumFeed)
        } catch {
            try variables.set("fs_game", to: previous.game)
            throw error
        }
        if !folders.game.matchesIgnoringCase(previous.game), !isSafeMode { addCommandText("exec q3config.cfg\n") }
        return true
    }

    /// Prints what the files had to say since the last call.
    ///
    /// Call it after opening the files, and after saving any.
    ///
    /// ```swift
    /// host.printFileNotices()
    /// ```
    public mutating func printFileNotices() {
        for notice in fileSystem.takeNotices() { print(notice.text) }
    }

    /// Lists the files of a folder (`FS_Dir_f`).
    ///
    /// - Parameter arguments: The line, with the folder and an optional extension.
    private mutating func listFolder(_ arguments: CommandArguments) {
        guard (2...3).contains(arguments.count) else {
            print("usage: dir <directory> [extension]\n")
            return
        }
        let names = fileSystem.listFiles(in: arguments[1], extension: arguments[2])
        print("Directory of \(arguments[1]) \(arguments[2])\n---------------\n")
        print(names.map { $0 + "\n" }.joined())
    }

    /// Lists the files whose paths match a pattern (`FS_NewDir_f`).
    ///
    /// - Parameter arguments: The line, with the pattern.
    private mutating func listMatches(_ arguments: CommandArguments) {
        guard arguments.count >= 2 else {
            print("usage: fdir <filter>\nexample: fdir *q3dm*.bsp\n")
            return
        }
        let paths = fileSystem.listFiles(matching: arguments[1])
        print("---------------\n" + paths.map { $0 + "\n" }.joined() + "\(paths.count) files listed\n")
    }

    /// Reads a file only so that its archive counts as used (`FS_TouchFile_f`).
    ///
    /// - Parameter arguments: The line, with the file's path.
    private mutating func touchFile(_ arguments: CommandArguments) {
        guard arguments.count == 2 else {
            print("Usage: touchFile <file>\n")
            return
        }
        fileSystem.touch(arguments[1])
    }
}
