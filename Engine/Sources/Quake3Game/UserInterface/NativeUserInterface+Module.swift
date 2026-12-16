// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The entry points the client calls (`vmMain`, `ui_main.c`).
extension NativeUserInterface: UserInterfaceModule {
    /// The version of the interface of `q3_ui` (`UI_API_VERSION` as `ui_local.h` redefines it).
    static let interfaceVersion: Int32 = 4

    /// Returns the version of the module's interface (`UI_GETAPIVERSION`).
    ///
    /// - Returns: 4, the version 1.32 runs `q3_ui` as.
    public func version() -> Int32 { Self.interfaceVersion }

    /// Registers the variables, reads the arenas and bots, fits the layout to the window and loads the menus'
    /// media (`UI_Init`, `ui_atoms.c`).
    ///
    /// - Parameter isConnecting: Ignored, as `q3_ui` ignores it.
    /// - Throws: `EngineError` when a file or a service fails.
    public mutating func initialise(isConnecting: Bool) throws(EngineError) {
        try registerVariables()
        try initialiseGameInformation()
        graphics = services.graphicsConfiguration()
        // lcc folds `1.0/480.0` and `640.0/480.0` in double and keeps them as floats; the rest is float.
        scale = Float(graphics.height) * Float(1.0 / 480.0)
        if graphics.width * 480 > graphics.height * 640 {
            bias = 0.5 * (Float(graphics.width) - Float(graphics.height) * Float(640.0 / 480.0))
        } else {
            bias = 0
        }
        try cacheMenuMedia()
        activeMenu = nil
        stack = []
    }

    /// Does nothing, as `UI_Shutdown` does nothing.
    public mutating func shutDown() {}

    /// Takes a key while the module catches keys (`UI_KeyEvent`).
    ///
    /// - Parameters:
    ///   - key: The key's number, with ``KeyNumber/characterFlag`` for a typed character.
    ///   - isDown: Whether it went down.
    /// - Throws: `EngineError` when the menu's work stops the level.
    public mutating func keyEvent(_ key: Int32, isDown: Bool) throws(EngineError) {
        try handleKey(key, isDown: isDown)
    }

    /// Takes a mouse movement (`UI_MouseEvent`).
    ///
    /// - Parameters:
    ///   - x: The movement across.
    ///   - y: The movement down.
    /// - Throws: `EngineError` when a callback stops the level.
    public mutating func mouseEvent(x: Int32, y: Int32) throws(EngineError) {
        try moveCursor(x: x, y: y)
    }

    /// Draws the menus and the cursor (`UI_Refresh`).
    ///
    /// - Parameter time: The client's real time.
    /// - Throws: `EngineError` when drawing stops the level.
    public mutating func refresh(time: Int32) throws(EngineError) {
        try draw(at: time)
    }

    /// Returns `true` if the active menu covers the screen while the module catches keys; otherwise, `false`
    /// (`UI_IsFullscreen`).
    ///
    /// - Returns: Whether the menu is full screen.
    public mutating func isFullscreen() -> Bool {
        guard let activeMenu, services.keyCatchers & Self.userInterfaceCatcher != 0 else { return false }
        return menus[activeMenu]?.isFullscreen ?? false
    }

    /// Opens a menu the client asks for (`UI_SetActiveMenu`).
    ///
    /// - Parameter menu: The `uiMenuCommand_t`.
    /// - Throws: `EngineError` when the menu can't be built.
    public mutating func setActiveMenu(_ menu: Int32) throws(EngineError) {
        try openMenu(menu)
    }

    /// Runs the console command in the client's arguments if it is the module's (`UI_ConsoleCommand`).
    ///
    /// - Parameter time: Ignored.
    /// - Returns: Whether the module knew it.
    /// - Throws: `EngineError` when the command stops the level.
    public mutating func consoleCommand(time: Int32) throws(EngineError) -> Bool {
        try runConsoleCommand()
    }

    /// Draws the connection screen (`UI_DrawConnectScreen`, `ui_connect.c`).
    ///
    /// - Parameter isOverlay: Whether it is drawn over the loading level.
    /// - Throws: `EngineError` when the menu media can't be loaded.
    public mutating func drawConnectScreen(isOverlay: Bool) throws(EngineError) {
        try drawConnectionScreen(isOverlay: isOverlay)
    }

    /// Returns `true`, as `q3_ui` does (`UI_HASUNIQUECDKEY`).
    ///
    /// - Returns: `true`.
    public func hasUniqueCDKey() -> Bool { true }
}
