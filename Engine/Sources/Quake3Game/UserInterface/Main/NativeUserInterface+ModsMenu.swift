// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The mods menu's items, as their `id`s in `ui_mods.c`.
enum ModsMenuItem: Int32 {
    /// Back (`ID_BACK`).
    case back = 10

    /// Load, which restarts the game in the chosen mod (`ID_GO`).
    case go = 11

    /// The list of mods (`ID_LIST`).
    case list = 12
}

extension NativeUserInterface {
    /// The most mods the menu lists (`MAX_MODS`).
    static let maximumMods = 64

    /// The list among the mods menu's items, after the banner and the frames.
    static let modsListIndex = 3

    /// Opens the list of mods, the base game first (`UI_ModsMenu` and `UI_Mods_MenuInit`, `ui_mods.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func modsMenu() throws(EngineError) {
        cacheModsMenu()
        menus[.mods] = MenuFramework(wrapsAround: true, isFullscreen: true)
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: ModsMenuItem.back.rawValue, callback: .mods,
            onRight: false)
        let go = button(
            "menu/art/load_0", focus: "menu/art/load_1", identifier: ModsMenuItem.go.rawValue, callback: .mods,
            onRight: true)
        var list = MenuItem(type: .scrollList, x: 320, y: 130)
        list.flags = [.pulseIfFocus, .centreJustify]
        list.callback = .mods
        list.identifier = ModsMenuItem.list.rawValue
        list.list.width = 48
        list.list.height = 14
        let names = loadMods()
        list.list.names = names
        list.list.count = Int32(names.count)
        for item in titleAndFrames("MODS") + [list, back, go] { try addItem(item, to: .mods) }
        try pushMenu(.mods)
    }

    /// Lists the mods' descriptions and keeps their folders (`UI_Mods_LoadMods` and `UI_Mods_ParseInfos`,
    /// `ui_mods.c`).
    ///
    /// Folders are cut to 15 bytes and descriptions to 47, and the list to 64 after its count is printed.
    ///
    /// - Returns: The descriptions, the base game's first.
    private mutating func loadMods() -> [String] {
        var descriptions = ["Quake III Arena"]
        mods.folders = [""]
        let names = services.listFiles(in: "$modlist", extension: "", capacity: 2048)
        for index in stride(from: 0, to: names.count - 1, by: 2) {
            mods.folders.append(String(gameBytes: Array(names[index].gameBytes.prefix(15))))
            descriptions.append(String(gameBytes: Array(names[index + 1].gameBytes.prefix(47))))
        }
        print("%i mods parsed\n", .integer(Int32(descriptions.count)))
        mods.folders = Array(mods.folders.prefix(Self.maximumMods))
        return Array(descriptions.prefix(Self.maximumMods))
    }

    /// Restarts the game in the chosen mod on Load, and closes the menu on Load or Back (`UI_Mods_MenuEvent`,
    /// `ui_mods.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the variable, the command or closing the menu fails.
    mutating func modsMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch ModsMenuItem(rawValue: identifier) {
        case .go:
            let chosen = Int(menus[.mods]?.items[Self.modsListIndex].value ?? 0)
            try services.setVariable("fs_game", to: mods.folders.indices.contains(chosen) ? mods.folders[chosen] : "")
            try services.executeText("vid_restart;", timing: .append)
            try popMenu()
        case .back: try popMenu()
        case .list, nil: break
        }
    }
}
