// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking

extension NativeClientGameServices {

    /// Returns the size of the window (`trap_GetGlconfig`).
    ///
    /// - Returns: The size in pixels.
    func screenSize() -> ScreenSize {
        ScreenSize(width: client.configuration.width, height: client.configuration.height)
    }

    /// Returns the configuration strings of the game state (`trap_GetGameState`).
    ///
    /// - Returns: All 1,024 strings.
    /// - Complexity: O(*n*) in the game state's size.
    func configurationStrings() -> [String] {
        (0..<GameStateText.count).map { client.level.gameState.string(at: $0) }
    }

    /// Returns the number and time of the last snapshot the client read (`trap_GetCurrentSnapshotNumber`).
    ///
    /// - Returns: The snapshot's number and server time.
    func currentSnapshotNumber() -> (number: Int32, serverTime: Int32) {
        (client.level.snapshot.messageNumber, client.level.snapshot.serverTime)
    }

    /// Returns a snapshot the client still holds, with at most 256 of its entities (`trap_GetSnapshot`,
    /// `CL_GetSnapshot` in `cl_cgame.c`).
    ///
    /// - Parameter number: The snapshot's number.
    /// - Returns: The snapshot, or `nil` when it is too old, was dropped, or its entities were overwritten.
    /// - Throws: `EngineError.drop(_:)` when the number is later than the client's last.
    func snapshot(_ number: Int32) throws(EngineError) -> ClientGameSnapshot? {
        let level = client.level
        guard number <= level.snapshot.messageNumber else {
            throw .drop("CL_GetSnapshot: snapshotNumber > cl.snapshot.messageNum")
        }
        guard level.snapshot.messageNumber &- number < Int32(ClientLevel.snapshotCount) else { return nil }
        let snapshot = level.snapshots[Int(number) & ClientLevel.snapshotMask]
        guard snapshot.isValid,
            level.parsedEntityNumber &- snapshot.firstEntity < Int32(ClientLevel.parsedEntityCount)
        else { return nil }
        var count = snapshot.numberOfEntities
        if count > GameClient.snapshotEntityLimit {
            client.printDeveloper("CL_GetSnapshot: truncated \(count) entities to \(GameClient.snapshotEntityLimit)\n")
            count = GameClient.snapshotEntityLimit
        }
        return ClientGameSnapshot(
            flags: snapshot.flags, ping: snapshot.ping, serverTime: snapshot.serverTime, areaMask: snapshot.areaMask,
            player: snapshot.player,
            entities: (0..<max(count, 0)).map { level.parsedEntity(snapshot.firstEntity &+ $0) },
            serverCommandSequence: snapshot.serverCommandNumber)
    }

    /// Makes a server command the current command (`trap_GetServerCommand`).
    ///
    /// - Parameter number: The command's number.
    /// - Returns: `true` if the module should run it; `false` when the client handled it.
    /// - Throws: `EngineError` when the command is gone, or disconnects.
    func serverCommand(_ number: Int32) throws(EngineError) -> Bool { try client.takeServerCommand(number) }

    /// Returns the number of the latest user command (`trap_GetCurrentCmdNumber`).
    ///
    /// - Returns: The number.
    func currentCommandNumber() -> Int32 { client.level.commandNumber }

    /// Returns a user command the client still holds (`trap_GetUserCmd`).
    ///
    /// - Parameter number: The command's number.
    /// - Returns: The command, or `nil` when it is too old.
    /// - Throws: `EngineError.drop(_:)` when the number is later than the latest.
    func userCommand(_ number: Int32) throws(EngineError) -> UserCommand? {
        let level = client.level
        guard number <= level.commandNumber else {
            throw .drop("CL_GetUserCmd: \(number) >= \(level.commandNumber)")
        }
        guard number > level.commandNumber &- Int32(ClientLevel.commandCount) else { return nil }
        return level.commands[Int(number) & ClientLevel.commandMask]
    }

    /// Sets the weapon and the mouse's scale the client puts in its user commands (`trap_SetUserCmdValue`).
    ///
    /// - Parameters:
    ///   - weapon: The weapon chosen.
    ///   - sensitivity: The scale of the mouse.
    func setUserCommandValue(weapon: Int32, sensitivity: Float) {
        client.level.cgameCommandValue = weapon
        client.level.cgameSensitivity = sensitivity
    }

    /// The input the module receives besides the game, as `KEYCATCH_*` bits (`trap_Key_GetCatcher` and
    /// `trap_Key_SetCatcher`).
    var keyCatchers: Int32 {
        get { client.keyCatchers.rawValue }
        set { client.keyCatchers = KeyCatchers(rawValue: newValue) }
    }
}
