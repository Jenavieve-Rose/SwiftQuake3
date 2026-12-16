// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that is a user interface module, as the client sees one: the eleven entry points of `vmMain` in
/// `q3_ui/ui_main.c` (`uiExport_t`, `ui_public.h`).
///
/// The client calls the retail bytecode through its machine and the native module through this protocol, with
/// the same arguments at the same moments, so the host can't tell them apart (design doc D-5).
/// ``NativeUserInterface`` conforms; it reaches the client only through ``UserInterfaceServices``.
///
/// ```swift
/// var ui = NativeUserInterface(services: services)
/// try ui.initialise(isConnecting: false)
/// try ui.refresh(time: 16)
/// ```
public protocol UserInterfaceModule: ~Copyable {
    /// Returns the version of the module's interface (`UI_GETAPIVERSION`): 4 for `q3_ui`.
    ///
    /// - Returns: The version.
    func version() -> Int32

    /// Registers the module's variables, reads the arenas and bots and loads the menus' media (`UI_INIT`).
    ///
    /// - Parameter isConnecting: Whether the client is between connecting and playing, which `q3_ui` ignores.
    /// - Throws: `EngineError` when a file or a service fails.
    mutating func initialise(isConnecting: Bool) throws(EngineError)

    /// Stops the module before the client unloads it (`UI_SHUTDOWN`).
    mutating func shutDown()

    /// Takes a key while the module catches keys (`UI_KEY_EVENT`).
    ///
    /// - Parameters:
    ///   - key: The key's number, with `K_CHAR_FLAG` (1,024) set for a typed character.
    ///   - isDown: Whether the key went down rather than up.
    /// - Throws: `EngineError` when the menu's work stops the level.
    mutating func keyEvent(_ key: Int32, isDown: Bool) throws(EngineError)

    /// Takes a mouse movement while the module catches keys (`UI_MOUSE_EVENT`).
    ///
    /// - Parameters:
    ///   - x: The movement across, in the 640 by 480 layout.
    ///   - y: The movement down.
    /// - Throws: `EngineError` when a menu's callback stops the level.
    mutating func mouseEvent(x: Int32, y: Int32) throws(EngineError)

    /// Draws the menus and the cursor at the client's real time (`UI_REFRESH`).
    ///
    /// - Parameter time: The client's real time, in milliseconds.
    /// - Throws: `EngineError` when a menu's drawing stops the level.
    mutating func refresh(time: Int32) throws(EngineError)

    /// Returns `true` if the menu on top covers the whole screen; otherwise, `false` (`UI_IS_FULLSCREEN`).
    ///
    /// - Returns: Whether the client may skip drawing what is behind it.
    mutating func isFullscreen() -> Bool

    /// Opens one of the menus the client asks for, or closes them (`UI_SET_ACTIVE_MENU`).
    ///
    /// - Parameter menu: The `uiMenuCommand_t`: 0 none, 1 the main menu, 2 the in-game menu, 3 the CD's and 4
    ///   the bad key's questions; other numbers print a warning.
    /// - Throws: `EngineError` when the menu can't be built.
    mutating func setActiveMenu(_ menu: Int32) throws(EngineError)

    /// Runs the console command in the client's arguments if it is one of the module's (`UI_CONSOLE_COMMAND`).
    ///
    /// - Parameter time: The client's real time, which `q3_ui` ignores.
    /// - Returns: `true` if the module knew the command; otherwise, `false`.
    /// - Throws: `EngineError` when the command stops the level.
    mutating func consoleCommand(time: Int32) throws(EngineError) -> Bool

    /// Draws the screen shown while the client connects and loads (`UI_DRAW_CONNECT_SCREEN`).
    ///
    /// - Parameter isOverlay: Whether it is drawn over the level as the level loads.
    /// - Throws: `EngineError` when drawing stops the level.
    mutating func drawConnectScreen(isOverlay: Bool) throws(EngineError)

    /// Returns `true` if the module keeps a CD key of its own; otherwise, `false` (`UI_HASUNIQUECDKEY`).
    ///
    /// - Returns: `true` for `q3_ui`, as id's comment asks of the base game.
    func hasUniqueCDKey() -> Bool
}
