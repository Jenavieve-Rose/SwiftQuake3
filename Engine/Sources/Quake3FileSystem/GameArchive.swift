// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The reasons an archive counts as used, which a pure server asks its clients about (`FS_GENERAL_REF` and the
/// others, `qcommon.h`).
///
/// ``GameFileSystem`` adds them to an archive as files are read from it, and
/// ``GameFileSystem/forgetReferences(_:)`` takes them away.
///
/// ```swift
/// files.forgetReferences([.clientGame, .userInterface])
/// ```
public struct ArchiveReferences: OptionSet, Equatable, Sendable {
    /// The reasons as bits, with id's values.
    public let rawValue: UInt8

    /// Creates a set from its bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// A file other than a script or a preview picture was read.
    public static let general = ArchiveReferences(rawValue: 1)

    /// The menu module, `ui.qvm`, was read.
    public static let userInterface = ArchiveReferences(rawValue: 2)

    /// The client's game module, `cgame.qvm`, was read.
    public static let clientGame = ArchiveReferences(rawValue: 4)

    /// The server's game module, `qagame.qvm`, was read.
    public static let serverGame = ArchiveReferences(rawValue: 8)

    /// Every reason.
    public static let all: ArchiveReferences = [.general, .userInterface, .clientGame, .serverGame]

    /// The endings of files that don't count as use, because they are read from every archive there is.
    private static let uncountedEndings = [
        ".shader", ".txt", ".cfg", ".config", ".bot", ".arena", ".menu",
    ]

    /// Creates the reasons that reading a file gives its archive (`FS_FOpenFileRead`, `files.c`).
    ///
    /// The modules' names and `levelshots` count only in lower case, as id looks for them.
    ///
    /// - Parameter path: The path the file was asked for by.
    init(reading path: GameFilePath) {
        self = []
        if !path.hasEnding(in: Self.uncountedEndings), !path.text.contains("levelshots") { insert(.general) }
        if path.text.contains("qagame.qvm") { insert(.serverGame) }
        if path.text.contains("cgame.qvm") { insert(.clientGame) }
        if path.text.contains("ui.qvm") { insert(.userInterface) }
    }
}

/// A PK3 in the search path, with what the game knows it by (`pack_t`, `files.c`).
///
/// ``SearchPath`` makes one for each archive in a game folder. Files are found by name through
/// ``entry(for:)``, and ``references`` records which kinds have been read.
///
/// ```swift
/// let archive = try GameArchive(at: url, shownAs: "/Games/Quake3/baseq3/pak0.pk3", gameFolder: "baseq3", feed: 0)
/// let script = archive.entry(for: path)
/// ```
struct GameArchive {
    /// The archive's file.
    let zip: ZipArchive

    /// The archive's path, as the console shows it.
    let consolePath: String

    /// The archive's file name without `.pk3`.
    let baseName: String

    /// The name of the game folder the archive is in.
    let gameFolder: String

    /// The checksum that identifies the archive.
    let checksum: UInt32

    /// The checksum for the running map, which proves that the client holds the archive.
    let pureChecksum: UInt32

    /// The reasons the archive counts as used.
    var references: ArchiveReferences = []

    /// The position in the archive's directory of each file, by its ``GameFilePath/archiveKey``.
    private let positions: [String: Int]

    /// Opens an archive (`FS_LoadZipFile`).
    ///
    /// Of files whose names differ only in case, the last one is found.
    ///
    /// - Parameters:
    ///   - url: The archive's location.
    ///   - consolePath: The archive's path, as the console shows it.
    ///   - gameFolder: The name of the game folder the archive is in.
    ///   - feed: The server's number for the running map, for ``pureChecksum``.
    /// - Throws: `MalformedDataError` when the file is not an archive that can be read.
    init(
        at url: URL, shownAs consolePath: String, gameFolder: String, feed: Int32
    ) throws(MalformedDataError) {
        zip = try ZipArchive(at: url, name: consolePath)
        self.consolePath = consolePath
        self.gameFolder = gameFolder
        baseName = String(diskText: url.deletingPathExtension().lastPathComponent)
        checksum = zip.checksum
        pureChecksum = zip.pureChecksum(feed: feed)
        let keys = zip.entries.enumerated().map { (GameFilePath.archiveKey(for: $1.name), $0) }
        positions = Dictionary(keys) { _, last in last }
    }

    /// Returns a file's entry.
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The entry, or `nil` when the archive doesn't hold the file.
    func entry(for path: GameFilePath) -> ZipEntry? {
        positions[path.archiveKey].map { zip.entries[$0] }
    }
}
