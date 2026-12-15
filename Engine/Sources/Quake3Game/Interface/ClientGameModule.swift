// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that is a `cgame` module, as the client sees one: the nine entry points of `vmMain` in `cg_main.c`.
///
/// The client calls the retail bytecode through its machine and the native module through this protocol, with the
/// same arguments at the same moments, so the host can't tell them apart (design doc D-5). ``NativeClientGame``
/// conforms; it reaches the client only through ``ClientGameServices``.
///
/// ```swift
/// var cgame = NativeClientGame(services: bridge)
/// try cgame.initialise(serverMessageNumber: 41, serverCommandSequence: 3, clientNumber: 0)
/// try cgame.drawActiveFrame(serverTime: 61_000, stereoView: 0, isDemoPlayback: true)
/// ```
public protocol ClientGameModule: ~Copyable {
    /// Loads the level's media and reads the game state, drawing the loading screen as it goes (`CG_INIT`).
    ///
    /// - Parameters:
    ///   - serverMessageNumber: The number of the last message the client read.
    ///   - serverCommandSequence: The number of the last server command the client has passed on.
    ///   - clientNumber: The player's slot on the server.
    /// - Throws: `EngineError` when the level can't be shown, such as a game state from another game.
    mutating func initialise(
        serverMessageNumber: Int32, serverCommandSequence: Int32, clientNumber: Int32
    ) throws(EngineError)

    /// Stops the module before the client unloads it (`CG_SHUTDOWN`).
    ///
    /// - Throws: `EngineError` when a service fails.
    mutating func shutDown() throws(EngineError)

    /// Runs the console command in the client's arguments if it is one of the module's (`CG_CONSOLE_COMMAND`).
    ///
    /// - Returns: `true` if the module knew the command; otherwise, `false`.
    /// - Throws: `EngineError` when the command stops the level.
    mutating func consoleCommand() throws(EngineError) -> Bool

    /// Draws a frame of the game at a server time (`CG_DRAW_ACTIVE_FRAME`).
    ///
    /// - Parameters:
    ///   - serverTime: The time to draw, in the server's milliseconds.
    ///   - stereoView: The eye to draw: 0 for both, 1 for the left, 2 for the right.
    ///   - isDemoPlayback: Whether the frames come from a demo.
    /// - Throws: `EngineError` when the snapshots or the media go wrong.
    mutating func drawActiveFrame(serverTime: Int32, stereoView: Int32, isDemoPlayback: Bool) throws(EngineError)

    /// Returns the client number of the player under the crosshair, or -1 (`CG_CROSSHAIR_PLAYER`).
    ///
    /// - Returns: The player's number, or -1 when there was none in the last second.
    mutating func crosshairPlayer() -> Int32

    /// Returns the client number of the player who last hurt the view's player, or -1 (`CG_LAST_ATTACKER`).
    ///
    /// - Returns: The player's number, or -1 when nobody has.
    mutating func lastAttacker() -> Int32

    /// Takes a key press while the module catches keys (`CG_KEY_EVENT`).
    ///
    /// - Parameters:
    ///   - key: The key's number.
    ///   - isDown: Whether the key went down rather than up.
    mutating func keyEvent(_ key: Int32, isDown: Bool)

    /// Takes a mouse movement while the module catches keys (`CG_MOUSE_EVENT`).
    ///
    /// - Parameters:
    ///   - x: The horizontal movement.
    ///   - y: The vertical movement.
    mutating func mouseEvent(x: Int32, y: Int32)

    /// Changes what the module does with keys and the mouse (`CG_EVENT_HANDLING`).
    ///
    /// - Parameter type: The new handling: 0 for none, 1 for the team menu, 2 for the scoreboard.
    mutating func eventHandling(_ type: Int32)
}
