// SPDX-License-Identifier: GPL-2.0-or-later

/// A call that the client makes of the user interface (`uiExport_t`, `ui_public.h`).
///
/// ```swift
/// try client.callUserInterface(.refresh, client.realTime)
/// ```
enum UserInterfaceExport: Int32, Sendable {
    /// Gives the version of the module's interface.
    case getVersion = 0

    /// Starts the module: whether the client is between connecting and playing.
    case initialise = 1

    /// Ends the module.
    case shutdown = 2

    /// Passes a key to the module while it catches keys: the key and whether it went down.
    case keyEvent = 3

    /// Passes the mouse to the module while it catches keys: the movement across and down.
    case mouseEvent = 4

    /// Draws the menus: the client's real time.
    case refresh = 5

    /// Gives whether a menu covers the whole screen.
    case isFullscreen = 6

    /// Opens a menu: the menu's number (see ``UserInterfaceMenu``).
    case setActiveMenu = 7

    /// Runs a console command if it is the module's: the client's real time. Gives whether it was.
    case consoleCommand = 8

    /// Draws the connection screen: whether it is drawn over the level as it loads.
    case drawConnectScreen = 9

    /// Gives whether the module needs a CD key of its own.
    case hasUniqueCDKey = 10
}

/// A menu the client opens (`uiMenuCommand_t`, `ui_public.h`).
///
/// ```swift
/// try client.callUserInterface(.setActiveMenu, UserInterfaceMenu.main.rawValue)
/// ```
enum UserInterfaceMenu: Int32, Sendable {
    /// No menu: the menus close.
    case none = 0

    /// The main menu, when the client is disconnected.
    case main = 1

    /// The menu over a game in progress.
    case inGame = 2

    /// The menu that asks for the CD.
    case needCD = 3
}
