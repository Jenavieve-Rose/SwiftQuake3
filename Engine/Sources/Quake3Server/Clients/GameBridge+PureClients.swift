// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game

/// How a pure server checks the archives its clients loaded (`SV_VerifyPaks_f`, `sv_client.c`).
extension GameBridge {
    /// Checks a client's proof of archives, the `cp` command, and drops the client when it fails
    /// (`SV_VerifyPaks_f`).
    ///
    /// The words of ``arguments`` are the level's number, the pure checksums of the archives the client's
    /// `cgame.qvm` and `ui.qvm` came from, `@`, the checksums of every archive the client used, and all of these
    /// combined with ``checksumFeed`` and their count. A pure server expects the client's modules to come from
    /// the archives its own would, every archive to be one the server has loaded, no checksum twice, and the
    /// combination to match. A proof for an earlier level is ignored. A server that isn't pure checks nothing.
    ///
    /// A client that fails gets one more snapshot, as an active client, before it is dropped.
    ///
    /// ```swift
    /// arguments = CommandArguments(tokenizing: "cp 16 -2107201075 -2107201075 @ -2107201075 ...")
    /// try verifyArchives(of: 0, in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails while the client is dropped.
    func verifyArchives<Game: GameModule & ~Copyable>(of client: Int, in game: inout Game) throws(EngineError) {
        guard variables.integer("sv_pure") != 0 else { return }
        if arguments[1].integerPrefix < checksumFeedServerID {
            return printDeveloper("ignoring outdated cp command from client \(clients[client].name)\n")
        }
        let isGood = isProofOfArchivesGood()
        clients[client].hasSentPureChecksums = true
        clients[client].isPureAuthentic = isGood
        guard !isGood else { return }
        clients[client].nextSnapshotTime = -1
        clients[client].connection = .active
        try sendMessages(to: [client], sendingFragments: false, in: &game)
        try dropClient(client, reason: "Unpure client detected. Invalid .PK3 files referenced!", in: &game)
    }

    /// Returns `true` if the words of ``arguments`` are a proof of archives this server accepts; otherwise,
    /// `false`.
    ///
    /// The steps and their order are id's, including its count: the last checksum is the combination, and the
    /// ones before it are the archives.
    ///
    /// - Returns: Whether the client's modules, archives and combination match the server's.
    private func isProofOfArchivesGood() -> Bool {
        guard let clientGame = files.pureChecksum(ofArchiveWith: "vm/cgame.qvm"),
            let userInterface = files.pureChecksum(ofArchiveWith: "vm/ui.qvm"), arguments.count >= 6
        else { return false }
        let expected = [clientGame, userInterface].map { Int32(bitPattern: $0) }
        for (offset, checksum) in expected.enumerated() {
            let word = arguments[2 + offset]
            if word.hasPrefix("@") || word.integerPrefix != checksum { return false }
        }
        guard arguments[4].hasPrefix("@") else { return false }
        let numbers = (5..<arguments.count).map { arguments[$0].integerPrefix }
        guard let combination = numbers.last else { return false }
        let archives = numbers.dropLast()
        guard Set(archives).count == archives.count else { return false }
        let loaded = CommandArguments(tokenizing: files.archivePureChecksums)
        let server = Set((0..<min(loaded.count, 1024)).map { loaded[$0].integerPrefix })
        guard archives.allSatisfy(server.contains) else { return false }
        let combined = archives.reduce(checksumFeed) { $0 ^ $1 } ^ Int32(archives.count)
        return combined == combination
    }
}
