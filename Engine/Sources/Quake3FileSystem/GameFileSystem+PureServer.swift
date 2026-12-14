// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import Synchronization

/// What pure servers and their clients tell each other about archives (`files.c`).
///
/// The texts are part of the network protocol: each number is the checksum as a signed decimal with a space
/// after it, and no text is longer than 8,191 bytes.
extension GameFileSystem {
    /// The checksums of all archives in search order, which a pure server sends (`FS_LoadedPakChecksums`).
    public var archiveChecksums: String {
        protocolText { state in state.searchPath.archives.map { Self.number($0.checksum) }.joined() }
    }

    /// The names of all archives in search order, without `.pk3` (`FS_LoadedPakNames`).
    public var archiveNames: String {
        protocolText { state in state.searchPath.archives.map(\.baseName).joined(separator: " ") }
    }

    /// The pure checksums of all archives in search order, which a server checks its clients' against
    /// (`FS_LoadedPakPureChecksums`).
    public var archivePureChecksums: String {
        protocolText { state in state.searchPath.archives.map { Self.number($0.pureChecksum) }.joined() }
    }

    /// The checksums of the archives a client needs (`FS_ReferencedPakChecksums`).
    ///
    /// They are the archives in use and all of a mod's own.
    public var neededArchiveChecksums: String {
        protocolText { state in
            state.searchPath.archives.filter(Self.isNeeded).map { Self.number($0.checksum) }.joined()
        }
    }

    /// The folders and names of the archives a client needs (`FS_ReferencedPakNames`).
    ///
    /// As in id's code, an archive that isn't needed still adds a space once the text has begun.
    public var neededArchiveNames: String {
        protocolText { state in
            state.searchPath.archives.reduce(into: "") { text, archive in
                if !text.isEmpty { text += " " }
                if Self.isNeeded(archive) { text += "\(archive.gameFolder)/\(archive.baseName)" }
            }
        }
    }

    /// The proof a client sends to a pure server (`FS_ReferencedPakPureChecksums`).
    ///
    /// It has the pure checksums of the archives that `cgame.qvm` and `ui.qvm` came from, an `@`, those of every
    /// archive in use, and all of these combined with the server's number and their count.
    public var proofOfArchives: String {
        protocolText { state in
            let archives = state.searchPath.archives
            let modules = [ArchiveReferences.clientGame, .userInterface].compactMap { module in
                archives.first { $0.references.contains(module) }
            }
            let used = archives.filter { $0.references.contains(.general) }
            let combined = used.reduce(UInt32(bitPattern: state.feed)) { $0 ^ $1.pureChecksum } ^ UInt32(used.count)
            return modules.map { Self.number($0.pureChecksum) }.joined() + "@ "
                + used.map { Self.number($0.pureChecksum) }.joined() + Self.number(combined)
        }
    }

    /// The checksum of the archive the server's game module came from, or an empty text
    /// (`FS_GamePureChecksum`).
    public var serverGameChecksum: String {
        state.withLock { state in
            let archive = state.searchPath.archives.last { $0.references.contains(.serverGame) }
            return archive.map { String(Int32(bitPattern: $0.checksum)) } ?? ""
        }
    }

    /// Returns the pure checksum of the archive a file would be read from (`FS_FileIsInPAK`).
    ///
    /// Loose files are passed over, and the archive doesn't count as used.
    ///
    /// ```swift
    /// let expected = files.pureChecksum(ofArchiveWith: "vm/cgame.qvm")
    /// ```
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The checksum, or `nil` when no allowed archive has the file.
    public func pureChecksum(ofArchiveWith path: String) -> UInt32? {
        guard let path = GameFilePath(path) else { return nil }
        return state.withLock { state in
            state.searchPath.archives.first { state.isAllowed($0) && $0.entry(for: path) != nil }?.pureChecksum
        }
    }

    /// Limits reading to a pure server's archives, or ends the limit (`FS_PureServerSetLoadedPaks`).
    ///
    /// The server's order takes effect at the next restart. When the limit ends and an order was applied, the
    /// files are opened again to undo it.
    ///
    /// ```swift
    /// try files.allowOnlyArchives(withChecksums: systemInfo["sv_paks"])
    /// ```
    ///
    /// - Parameter text: The server's checksums, separated by spaces. Empty allows every archive and loose file.
    /// - Throws: `EngineError` when the files can't be opened again.
    public func allowOnlyArchives(withChecksums text: String) throws(EngineError) {
        let words = text.gameBytes.split { $0.isGameWhitespace }
        let checksums = words.prefix(Self.allowedArchiveLimit).map { word in
            UInt32(bitPattern: String(gameBytes: word).integerPrefix)
        }
        try state.withLock { state throws(EngineError) in try state.allowOnly(checksums) }
    }

    /// Forgets that archives were used (`FS_ClearPakReferences`).
    ///
    /// ```swift
    /// files.forgetReferences()
    /// ```
    ///
    /// - Parameter references: The kinds of use to forget.
    public func forgetReferences(_ references: ArchiveReferences = .all) {
        state.withLock { $0.removeReferences(references) }
    }

    /// The most archives a server can name (`MAX_SEARCH_PATHS`, `files.c`).
    private static let allowedArchiveLimit = 4096

    /// The size of id's buffer for a text in bytes, with its terminating zero (`BIG_INFO_STRING`, `q_shared.h`).
    private static let textSize = 8192

    /// Returns a text made from the state, cut to the length the protocol allows.
    ///
    /// - Parameter body: The closure that makes the text from the state it is given.
    /// - Returns: The text.
    private func protocolText(_ body: (FileSystemState) -> String) -> String {
        String(gameBytes: state.withLock { body($0) }.gameBytes.prefix(Self.textSize - 1))
    }

    /// Returns a checksum as the protocol writes it.
    ///
    /// - Parameter checksum: The checksum.
    /// - Returns: The signed decimal number and a space.
    private static func number(_ checksum: UInt32) -> String { "\(Int32(bitPattern: checksum)) " }

    /// Returns `true` if a client needs an archive; otherwise, `false`.
    ///
    /// - Parameter archive: The archive.
    /// - Returns: `true` if the archive is in use or outside the base game's folder; otherwise, `false`.
    private static func isNeeded(_ archive: GameArchive) -> Bool {
        !archive.references.isEmpty || !archive.gameFolder.lowercasedASCII.hasPrefix(BaseGame.directoryName)
    }
}
