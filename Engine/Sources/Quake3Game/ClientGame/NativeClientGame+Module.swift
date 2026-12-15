// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame: ClientGameModule {
    /// Loads the level's media and reads the game state (`CG_INIT`, `vmMain`, `cg_main.c`).
    ///
    /// - Parameters:
    ///   - serverMessageNumber: The number of the snapshot the client has reached.
    ///   - serverCommandSequence: The number of the last server command the client has.
    ///   - clientNumber: The client the snapshots are for.
    /// - Throws: `EngineError.drop(_:)` when the server runs another game, or a file is malformed.
    public mutating func initialise(
        serverMessageNumber: Int32, serverCommandSequence: Int32, clientNumber: Int32
    ) throws(EngineError) {
        try start(
            serverMessageNumber: serverMessageNumber, serverCommandSequence: serverCommandSequence,
            clientNumber: clientNumber)
    }

    /// Does nothing, as baseq3's `CG_Shutdown` does nothing (`CG_SHUTDOWN`).
    public mutating func shutDown() throws(EngineError) {}

    /// Runs the console command being run if it is the module's (`CG_CONSOLE_COMMAND`).
    ///
    /// - Returns: `true` if the module ran it; `false` when the client should send it to the server.
    /// - Throws: `EngineError` when the command's work fails.
    public mutating func consoleCommand() throws(EngineError) -> Bool { try runConsoleCommand() }

    /// Draws a frame of the game, or the loading screen before the first snapshot (`CG_DRAW_ACTIVE_FRAME`).
    ///
    /// - Parameters:
    ///   - serverTime: The server time the frame shows.
    ///   - stereoView: The eye: 0 for a single view, 1 left, 2 right.
    ///   - isDemoPlayback: Whether a demo is playing.
    /// - Throws: `EngineError` when the frame's work fails.
    public mutating func drawActiveFrame(serverTime: Int32, stereoView: Int32, isDemoPlayback: Bool) throws(EngineError)
    {
        try drawFrame(serverTime: serverTime, stereoView: stereoView, isDemoPlayback: isDemoPlayback)
    }

    /// Does nothing; baseq3 takes no keys itself (`CG_KEY_EVENT`).
    ///
    /// - Parameters:
    ///   - key: The key's number.
    ///   - isDown: Whether it went down.
    public mutating func keyEvent(_ key: Int32, isDown: Bool) {}

    /// Does nothing; baseq3 takes no mouse itself (`CG_MOUSE_EVENT`).
    ///
    /// - Parameters:
    ///   - x: The horizontal movement.
    ///   - y: The vertical movement.
    public mutating func mouseEvent(x: Int32, y: Int32) {}

    /// Does nothing; baseq3 takes no events itself (`CG_EVENT_HANDLING`).
    ///
    /// - Parameter type: The kind of event handling.
    public mutating func eventHandling(_ type: Int32) {}
}
