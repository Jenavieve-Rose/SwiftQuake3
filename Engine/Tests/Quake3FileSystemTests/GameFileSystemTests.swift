// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3FileSystem

/// Tests of what the traces of id's code can't show: refused paths, the folder for saved files, damaged
/// archives and use from several tasks (T2.1, T2.2 and T2.7).
@Suite("GameFileSystem")
struct GameFileSystemTests {
    /// The folder that holds the test's `data` and `home` folders.
    private let workspace: TemporaryWorkspace

    /// The folders of the base game in ``workspace``.
    private let folders: GameFolders

    /// Creates a base game with one archive.
    ///
    /// - Throws: The file system's error when the files can't be made.
    init() throws {
        workspace = try TemporaryWorkspace()
        folders = GameFolders(
            data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
        var builder = ZipBuilder()
        builder.add("default.cfg", "unbindall\n")
        builder.add("which.txt", "archive")
        builder.add("../outside.txt", "climbs")
        builder.add("q3key", "secret")
        builder.add("big.bin", [UInt8](repeating: 7, count: 300_000))
        try workspace.write(builder.data, to: "data/baseq3/pak0.pk3")
    }

    /// Returns a file's text.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - files: The file system.
    /// - Returns: The text, or `nil` when there is no such file.
    /// - Throws: `MalformedDataError` from a damaged archive.
    private func text(_ path: String, in files: GameFileSystem) throws -> String? {
        try files.contents(of: path).map { String(gameBytes: $0) }
    }

    @Test("A mod's loose file wins over the base game's archives, and an archive over loose files beside it")
    func ordersPlaces() throws {
        try workspace.write(Data("loose".utf8), to: "data/baseq3/which.txt")
        #expect(try text("which.txt", in: GameFileSystem(folders: folders)) == "archive")
        try workspace.write(Data("mod".utf8), to: "data/mod/which.txt")
        var mod = folders
        mod.game = "mod"
        #expect(try text("which.txt", in: GameFileSystem(folders: mod)) == "mod")
    }

    @Test(
        "A path that climbs out, is empty, too long or holds a zero byte is refused everywhere",
        arguments: [
            "", "/", "\\", "..", "../outside.txt", "..\\outside.txt", "a/../../outside.txt", "a/..", "a::b",
            "which.txt\0.cfg", "/../outside.txt", String(repeating: "a", count: 256), "\0",
        ])
    func refusesPath(path: String) throws {
        try workspace.write(Data("outside".utf8), to: "data/outside.txt")
        let files = try GameFileSystem(folders: folders)
        #expect(try files.contents(of: path) == nil)
        #expect(!files.fileExists(at: path) && !files.savedFileExists(at: path))
        #expect(files.pureChecksum(ofArchiveWith: path) == nil)
        for mode in [GameFileMode.reading, .writing, .appending, .appendingSynchronously] {
            #expect(try files.open(path, for: mode) == nil)
        }
        #expect(!files.save([1], to: path))
        #expect(!FileManager.default.fileExists(atPath: folders.saved.path))
    }

    @Test("An absolute path means one below the game's folders")
    func keepsAbsolutePathInside() throws {
        let files = try GameFileSystem(folders: folders)
        #expect(try files.contents(of: "/etc/hosts") == nil)
        #expect(files.save([1], to: "/etc/hosts"))
        #expect(FileManager.default.fileExists(atPath: folders.saved.appending(path: "baseq3/etc/hosts").path))
    }

    @Test("The CD key can't be read, in any case or place")
    func hidesKey() throws {
        try workspace.write(Data("secret".utf8), to: "data/baseq3/q3key")
        let files = try GameFileSystem(folders: folders)
        for path in ["q3key", "Q3KEY", "/q3key", "./q3key"] { #expect(try files.contents(of: path) == nil) }
        #expect(try files.open("q3key", for: .reading) == nil)
    }

    @Test("Links can't lead a saved file out of its folder")
    func refusesLinkOut() throws {
        let outside = try workspace.makeDirectory("outside")
        try workspace.write(Data("mine".utf8), to: "outside/file.txt")
        let game = try workspace.makeDirectory("home/baseq3")
        let manager = FileManager.default
        try manager.createSymbolicLink(at: game.appending(path: "folder"), withDestinationURL: outside)
        try manager.createSymbolicLink(
            at: game.appending(path: "file.txt"), withDestinationURL: outside.appending(path: "file.txt"))
        try manager.createSymbolicLink(
            at: game.appending(path: "new.txt"), withDestinationURL: outside.appending(path: "new.txt"))
        let before = try TemporaryWorkspace.snapshot(of: outside)
        let files = try GameFileSystem(folders: folders)
        for path in ["folder/new.txt", "folder/deep/new.txt", "file.txt", "new.txt"] {
            #expect(!files.save([1], to: path), "\(path)")
            #expect(try files.open(path, for: .appending) == nil, "\(path)")
        }
        #expect(try TemporaryWorkspace.snapshot(of: outside) == before)
    }

    @Test("Saved files can't be put among the player's data, or the other way round")
    func keepsFoldersApart() throws {
        for (data, saved) in [("data", "data"), ("data", "data/baseq3/saved"), ("data/baseq3/../..", "home")] {
            let mixed = GameFolders(
                data: workspace.root.appending(path: data), saved: workspace.root.appending(path: saved))
            #expect(throws: EngineError.self) { try GameFileSystem(folders: mixed) }
        }
        let link = workspace.root.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folders.data)
        #expect(throws: EngineError.self) { try GameFileSystem(folders: GameFolders(data: folders.data, saved: link)) }
    }

    @Test(
        "A game that isn't the name of a folder is refused",
        arguments: ["..", "../x", "a/b", "a\\b", "c:", ".x", "a\0"])
    func refusesGame(name: String) throws {
        let files = try GameFileSystem(folders: folders)
        var other = folders
        other.game = name
        #expect(throws: EngineError.self) { try files.restart(folders: other, checksumFeed: 0) }
        #expect(try text("which.txt", in: files) == "archive")
    }

    @Test("Nothing is created or changed in the player's data, whatever is done")
    func leavesDataAlone() throws {
        let before = try TemporaryWorkspace.snapshot(of: folders.data)
        let files = try GameFileSystem(folders: folders)
        files.save([1, 2], to: "q3config.cfg")
        files.save([1, 2], to: "pak0.pk3")
        files.save([1, 2], to: "which.txt")
        let log = try #require(try files.open("games.log", for: .appending))
        try files.write([3], to: log.handle)
        files.close(log.handle)
        _ = (files.mods(), files.listFiles(in: ""), files.listFiles(matching: "*"))
        try files.restart(folders: folders, checksumFeed: 4)
        _ = try files.contents(of: "big.bin")
        #expect(try TemporaryWorkspace.snapshot(of: folders.data) == before)
        let saved = try FileManager.default.contentsOfDirectory(atPath: folders.saved.path)
        #expect(saved == ["baseq3"])
    }

    @Test("Without default.cfg nothing opens, and a game change falls back to the one before")
    func needsDefaultConfiguration() throws {
        let files = try GameFileSystem(folders: folders)
        try files.allowOnlyArchives(withChecksums: "12345")
        #expect(throws: EngineError.drop("Invalid game folder")) {
            try files.restart(folders: folders, checksumFeed: 1)
        }
        #expect(try text("which.txt", in: files) == "archive")
        let empty = GameFolders(data: workspace.root.appending(path: "nowhere"), saved: folders.saved)
        #expect(throws: EngineError.fatal("Couldn't load default.cfg")) { try GameFileSystem(folders: empty) }
    }

    @Test("A damaged archive is left out with a notice that says where the damage is")
    func reportsDamagedArchive() throws {
        try workspace.write(Data("broken".utf8), to: "data/baseq3/pak1.pk3")
        let files = try GameFileSystem(folders: folders)
        #expect(try text("which.txt", in: files) == "archive")
        let notices = files.takeNotices().map(\.text)
        #expect(notices.contains { $0.contains("skipped") && $0.contains("pak1.pk3") && $0.contains("end record") })
        #expect(files.takeNotices().isEmpty)
    }

    @Test("There are 63 handles, and using one that isn't open is an error")
    func limitsHandles() throws {
        let files = try GameFileSystem(folders: folders)
        let opened = try (1...63).map { _ in try #require(try files.open("which.txt", for: .reading)).handle }
        #expect(opened.map(\.rawValue) == Array(1...63))
        #expect(throws: EngineError.drop("FS_HandleForFile: none free")) {
            try files.open("which.txt", for: .reading)
        }
        files.close(opened[4])
        #expect(try files.open("which.txt", for: .reading)?.handle == opened[4])
        for number: Int32 in [-1, 64, .max, .min] {
            #expect(throws: EngineError.self) { try files.read(upTo: 1, from: GameFileHandle(rawValue: number)) }
            #expect(throws: EngineError.self) { try files.write([1], to: GameFileHandle(rawValue: number)) }
            files.close(GameFileHandle(rawValue: number))
        }
        #expect(throws: EngineError.self) { try files.write([1], to: opened[0]) }
        #expect(try files.read(upTo: -5, from: opened[0]).isEmpty)
        #expect(try files.read(upTo: .max, from: opened[0]).count == 7)
    }

    @Test("Several tasks read at once, while another restarts, and all get whole files")
    func readsInParallel() async throws {
        let files = try GameFileSystem(folders: folders)
        let expected = [UInt8](repeating: 7, count: 300_000)
        let folders = folders
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<16 { group.addTask { try files.contents(of: "big.bin") == expected } }
            group.addTask {
                for feed: Int32 in 0..<8 { try files.restart(folders: folders, checksumFeed: feed) }
                return true
            }
            for try await isWhole in group { #expect(isWhole) }
        }
    }

    @Test("An archive replaced on disk keeps giving the files it had when it was opened")
    func keepsOpenArchive() throws {
        let files = try GameFileSystem(folders: folders)
        let archive = folders.data.appending(path: "baseq3/pak0.pk3")
        try FileManager.default.removeItem(at: archive)
        try Data("gone".utf8).write(to: archive)
        #expect(try text("which.txt", in: files) == "archive")
    }
}
