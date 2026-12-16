// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The menu stack, the client's menus and the console commands (`ui_atoms.c`, `ui_main.c`).
extension NativeUserInterface {
    /// Registers the module's variables in the order of `cvarTable` (`UI_RegisterCvars`, `ui_main.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be made.
    mutating func registerVariables() throws(EngineError) {
        for setting in UserInterfaceSetting.allCases {
            let row = setting.row
            settings[setting.rawValue] = try services.registerVariable(
                named: row.name, defaultValue: row.defaultValue, flags: row.flags)
        }
    }

    /// Brings the module's copies of its variables up to date (`UI_UpdateCvars`, `ui_main.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when a value is too long for the copy.
    mutating func updateVariables() throws(EngineError) {
        for index in settings.indices {
            try services.update(&settings[index])
        }
    }

    /// Opens a menu on top of the others, or goes back to it if it is open, and gives the cursor to its first
    /// item that takes input (`UI_PushMenu`, `ui_atoms.c`).
    ///
    /// ```swift
    /// try pushMenu(.main)
    /// ```
    ///
    /// - Parameter menu: The menu, built in ``menus``.
    /// - Throws: `EngineError.drop(_:)` when eight menus are open already.
    mutating func pushMenu(_ menu: MenuIdentifier) throws(EngineError) {
        // A menu opened again by a key that opens it closes the menus above it.
        if let index = stack.firstIndex(of: menu) {
            stack.removeSubrange(index...)
        }
        guard stack.count < Self.maximumMenuDepth else { throw error("UI_PushMenu: menu stack overflow") }
        stack.append(menu)
        activeMenu = menu
        menus[menu, default: MenuFramework()].cursor = 0
        menus[menu, default: MenuFramework()].previousCursor = 0
        playsEnterSound = true
        services.keyCatchers = Self.userInterfaceCatcher
        let items = menus[menu]?.items ?? []
        if let first = items.firstIndex(where: { $0.flags.isDisjoint(with: [.grayed, .mouseOnly, .inactive]) }) {
            menus[menu, default: MenuFramework()].previousCursor = -1
            try setCursor(of: menu, to: first)
        }
        isFirstDraw = true
    }

    /// Closes the menu on top, playing the sound of a menu closing, and shows the one under it or none
    /// (`UI_PopMenu`, `ui_atoms.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when no menu is open; `EngineError` when the sound or letting the keys up
    ///   fails.
    mutating func popMenu() throws(EngineError) {
        try services.startLocalSound(media.outSound, channel: Self.localSoundChannel)
        guard !stack.isEmpty else { throw error("UI_PopMenu: menu stack underflow") }
        stack.removeLast()
        if let top = stack.last {
            activeMenu = top
            isFirstDraw = true
        } else {
            try forceMenuOff()
        }
    }

    /// Closes every menu, gives the keys back to the game and unpauses it (`UI_ForceMenuOff`, `ui_atoms.c`).
    ///
    /// - Throws: `EngineError` when letting the keys up or setting the variable fails.
    mutating func forceMenuOff() throws(EngineError) {
        stack = []
        activeMenu = nil
        services.keyCatchers = services.keyCatchers & ~Self.userInterfaceCatcher
        try services.clearKeyStates(in: &self)
        try services.setVariable("cl_paused", to: "0")
    }

    /// Starts the demos that play behind the main menu (`UI_StartDemoLoop`, `ui_atoms.c`).
    ///
    /// - Throws: `EngineError` when queuing the text fails.
    func startDemoLoop() throws(EngineError) {
        try services.executeText("d1\n", timing: .append)
    }

    /// Opens the menu the client asks for, after loading the media every menu needs (`UI_SetActiveMenu`,
    /// `ui_atoms.c`).
    ///
    /// The CD's and the bad key's questions quit the game when the player says no. Other numbers, the team's
    /// and the postgame's included, print a warning, as id's debug build does.
    ///
    /// - Parameter menu: The `uiMenuCommand_t`.
    /// - Throws: `EngineError` when the menu can't be built.
    mutating func openMenu(_ menu: Int32) throws(EngineError) {
        try cacheMenuMedia()
        switch menu {
        case 0: try forceMenuOff()
        case 1: try mainMenu()
        case 2:
            try services.setVariable("cl_paused", to: "1")
            try inGameMenu()
        case 3: try confirmMenu("Insert the CD", drawing: nil, action: .quitIfRefused)
        case 4: try confirmMenu("Bad CD Key", drawing: nil, action: .quitIfRefused)
        default: print("UI_SetActiveMenu: bad enum %d\n", .integer(menu))
        }
    }

    /// Runs the console command in the client's arguments if it is one of the module's (`UI_ConsoleCommand`,
    /// `ui_atoms.c`).
    ///
    /// - Returns: `true` if the module knew the command; otherwise, `false`.
    /// - Throws: `EngineError` when the command stops the level.
    mutating func runConsoleCommand() throws(EngineError) -> Bool {
        let command = String(gameBytes: services.argument(0).gameBytes.prefix(Self.stringCapacity - 1))
        try cacheMenuMedia()
        switch command.lowercasedASCII {
        case "levelselect": try singlePlayerLevelMenuCommand()
        case "postgame": try singlePlayerPostgameMenuCommand()
        case "ui_cache": try cacheAllMenus()
        case "ui_cinematics": try cinematicsMenuCommand()
        case "ui_teamorders": try teamOrdersMenuCommand()
        case "iamacheater": try unlockSinglePlayer()
        case "iamamonkey": try unlockMedals()
        case "ui_cdkey": try cdKeyMenuCommand()
        default: return false
        }
        return true
    }

    /// The size of id's buffers for a command's words and a variable's value (`MAX_STRING_CHARS`).
    static let stringCapacity = 1024

    /// Returns a variable's value as the module's 1,024-byte buffer holds it (`UI_Cvar_VariableString`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value, cut to 1,023 bytes.
    func variableText(_ name: String) -> String {
        String(gameBytes: services.variableText(name).gameBytes.prefix(Self.stringCapacity - 1))
    }
}
