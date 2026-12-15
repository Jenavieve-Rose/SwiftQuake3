// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The number of id's archives in each of its games, which are never downloaded (`NUM_ID_PAKS`, `files.c`).
    static let idArchiveCount = 9

    /// Keeps the archives the server uses, from its `sv_referencedPaks` and `sv_referencedPakNames`
    /// (`FS_PureServerSetReferencedPaks`, `files.c`).
    ///
    /// - Parameters:
    ///   - checksums: The archives' checksums as signed decimals separated by spaces.
    ///   - names: Their folders and names without `.pk3`, separated by spaces.
    func setReferencedArchives(checksums: String, names: String) {
        let numbers = checksums.split(separator: " ").map { String($0).integerPrefix }
        let paths = names.split(separator: " ").map(String.init)
        serverArchives = numbers.enumerated().map { index, checksum in
            (checksum: checksum, name: index < paths.count ? paths[index] : "")
        }
    }

    /// Returns the archives the server uses that the client lacks (`FS_ComparePaks`, `files.c`).
    ///
    /// id's archives are left out: they are never downloaded.
    ///
    /// - Parameter isDownloadList: `true` for the `@remote@local` list downloads take; `false` for the lines the
    ///   warning prints.
    /// - Returns: The list, or an empty text when nothing is missing.
    func missingArchives(asDownloadList isDownloadList: Bool) -> String {
        let loaded = Set(files.archiveChecksums.split(separator: " ").map { String($0).integerPrefix })
        var text = ""
        for archive in serverArchives where !archive.name.isEmpty && !loaded.contains(archive.checksum) {
            let isIdArchive = ["baseq3", "missionpack"].contains { game in
                (0..<Self.idArchiveCount).contains { archive.name.matchesIgnoringCase("\(game)/pak\($0)") }
            }
            guard !isIdArchive else { continue }
            let path = "\(archive.name).pk3"
            let exists = files.savedFileExists(at: path)
            if isDownloadList {
                let checksum = String(UInt32(bitPattern: archive.checksum), radix: 16)
                let padded = String(repeating: "0", count: max(0, 8 - checksum.count)) + checksum
                text += "@\(path)@" + (exists ? "\(archive.name).\(padded).pk3" : path)
            } else {
                text += path + (exists ? " (local file exists with wrong checksum)" : "") + "\n"
            }
        }
        return String(text.prefix(1023))
    }

    /// Opens the game's files again when the server's checksum feed or `fs_game` changed, clearing the sound
    /// buffer as id's restart does (`FS_ConditionalRestart`, `files.c`).
    ///
    /// id's `FS_Startup` reads the CD key with `FS_SV_FOpenFileRead`, which clears the sound buffer so that sound
    /// doesn't stutter while the disk works; the port's file system reads no key, so the client clears it here.
    ///
    /// - Throws: `EngineError` when the new game can't run.
    func restartFilesIfNeeded() throws(EngineError) {
        if try shell.restartFileSystemIfNeeded(checksumFeed: connection.checksumFeed) { sound.clearBuffer() }
    }

    /// Starts downloading what's missing, or loads the level when nothing is (`CL_InitDownloads`).
    ///
    /// - Throws: `EngineError` when the level can't be loaded.
    func startDownloads() throws(EngineError) {
        if variables.integer("cl_allowDownload") == 0 {
            let missing = missingArchives(asDownloadList: false)
            if !missing.isEmpty {
                print(
                    "\nWARNING: You are missing some files referenced by the server:\n\(missing)"
                        + "You might not be able to join the game\n"
                        + "Go to the setting menu to turn on autodownload, or get the file elsewhere\n\n")
            }
        } else {
            let list = missingArchives(asDownloadList: true)
            if !list.isEmpty {
                connection.download.list = list
                print("Need paks: \(list)\n")
                state = .connected
                return try nextDownload()
            }
        }
        try downloadsComplete()
    }

    /// Loads the level once the downloads are done, or restarts the files to read what came (`CL_DownloadsComplete`).
    ///
    /// - Throws: `EngineError` when the level can't be loaded.
    func downloadsComplete() throws(EngineError) {
        if connection.download.restartsFiles {
            connection.download.restartsFiles = false
            try files.restart(folders: files.folders, checksumFeed: connection.checksumFeed)
            shell.printFileNotices()
            sound.clearBuffer()
            try addReliableCommand("donedl")
            return
        }
        state = .loading
        try setVariable("r_uiFullScreen", to: "0")
        try flushMemory()
        isClientGameStarted = true
        try startClientGame()
        try sendPureChecksums()
        for _ in 0..<3 { try writePacketNow() }
    }

    /// Asks the server for the next file of the list, or loads the level (`CL_NextDownload`, `CL_BeginDownload`).
    ///
    /// - Throws: `EngineError` when the level can't be loaded.
    private func nextDownload() throws(EngineError) {
        var list = Substring(connection.download.list)
        guard !list.isEmpty else { return try downloadsComplete() }
        if list.hasPrefix("@") { list = list.dropFirst() }
        guard let split = list.firstIndex(of: "@") else { return try downloadsComplete() }
        let remote = String(list[..<split])
        let rest = list[list.index(after: split)...]
        let local = rest.prefix { $0 != "@" }
        connection.download.list = String(rest.dropFirst(local.count))
        printDeveloper(
            "***** CL_BeginDownload *****\nLocalname: \(local)\nRemotename: \(remote)\n****************************\n")
        connection.download.name = String(local)
        connection.download.temporaryName = "\(local).tmp"
        try setVariable("cl_downloadName", to: remote)
        try setVariable("cl_downloadSize", to: "0")
        try setVariable("cl_downloadCount", to: "0")
        _ = try variables.set("cl_downloadTime", to: Float(realTime))
        connection.download.block = 0
        connection.download.bytes = nil
        try addReliableCommand("download \(remote)")
        connection.download.restartsFiles = true
    }

    /// Reads a block of a download, saving the file at the empty block that ends it (`CL_ParseDownload`,
    /// `cl_parse.c`).
    ///
    /// The file is kept in memory until it ends, then saved under the game's saved folder: a download for another
    /// game's folder can't be saved (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameter message: The message, at the block.
    /// - Throws: `EngineError.drop(_:)` when the server refuses the download; `MalformedDataError` when the message
    ///   ends early.
    func parseDownload(_ message: inout MessageReader) throws {
        let block = Int32(try message.read() as Int16)
        if block == 0 {
            connection.download.size = try message.read()
            _ = try variables.set("cl_downloadSize", to: Float(connection.download.size))
            if connection.download.size < 0 { throw EngineError.drop(message.readText()) }
        }
        let size = Int(try message.read() as Int16)
        let data = size > 0 ? try message.readBytes(size) : []
        guard connection.download.block == block else {
            return printDeveloper("CL_ParseDownload: Expected block \(connection.download.block), got \(block)\n")
        }
        if connection.download.bytes == nil {
            guard !connection.download.temporaryName.isEmpty else {
                print("Server sending download, but no download was requested\n")
                return try addReliableCommand("stopdl")
            }
            connection.download.bytes = []
        }
        connection.download.bytes?.append(contentsOf: data)
        try addReliableCommand("nextdl \(connection.download.block)")
        connection.download.block &+= 1
        _ = try variables.set("cl_downloadCount", to: Float(connection.download.bytes?.count ?? 0))
        guard size <= 0 else { return }
        let game = files.folders.game.isEmpty ? "baseq3" : files.folders.game
        let name = connection.download.name
        if let bytes = connection.download.bytes, name.lowercased().hasPrefix(game.lowercased() + "/") {
            if !files.save(bytes, to: String(name.dropFirst(game.count + 1))) { print("Could not create \(name)\n") }
        } else {
            print("Could not create \(connection.download.temporaryName)\n")
        }
        connection.download.bytes = nil
        connection.download.name = ""
        connection.download.temporaryName = ""
        try setVariable("cl_downloadName", to: "")
        try writePacketNow()
        try writePacketNow()
        try nextDownload()
    }

    /// Tells a pure server which archives the client's modules came from (`CL_SendPureChecksums`).
    ///
    /// The command is `Yf`, the server's number and ``Quake3FileSystem/GameFileSystem/proofOfArchives``, with
    /// its first two characters moved up by 10 as id's are, to make `cp`.
    ///
    /// - Throws: `EngineError` when the reliable commands overflow.
    func sendPureChecksums() throws(EngineError) {
        var bytes = Array("Yf \(level.serverID) \(files.proofOfArchives)".gameBytes.prefix(1023))
        for index in 0..<2 { bytes[index] &+= 10 }
        try addReliableCommand(String(gameBytes: bytes))
    }
}
