// SPDX-License-Identifier: GPL-2.0-or-later

/// A call that the client makes of the cgame (`cgameExport_t`, `cg_public.h`).
///
/// ```swift
/// try client.callClientGame(.drawActiveFrame, serverTime, 0, 1)
/// ```
enum ClientGameExport: Int32, Sendable {
    /// Starts the cgame on a level: the number of the last message, of the last server command and the player's client
    /// number.
    case initialise = 0

    /// Ends the cgame.
    case shutdown = 1

    /// Runs a console command if it is the cgame's, whose words it reads with ``ClientGameImport/argument``. Gives
    /// whether it was.
    case consoleCommand = 2

    /// Draws a frame: the server's time, the stereo frame and whether a demo plays.
    case drawActiveFrame = 3

    /// Gives the player under the crosshair, or -1.
    case crosshairPlayer = 4

    /// Gives the player who last hurt this one, or -1.
    case lastAttacker = 5

    /// Passes a key to the cgame while it catches keys: the key and whether it went down.
    case keyEvent = 6

    /// Passes the mouse to the cgame while it catches keys: the movement across and down.
    case mouseEvent = 7

    /// Tells the cgame that it lost the keys: the kind of handling, 0 for none.
    case eventHandling = 8
}
