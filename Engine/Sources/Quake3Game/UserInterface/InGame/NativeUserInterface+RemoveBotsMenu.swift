// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The remove-bots menu's buttons and arrows, as their `id`s in `ui_removebots.c`.
///
/// The names have `id`s from ``NativeUserInterface/firstBotName``, as in the add-bots menu.
///
/// ```swift
/// let item = RemoveBotsMenuItem(rawValue: 12)  // .delete
/// ```
enum RemoveBotsMenuItem: Int32 {
    /// The arrow that scrolls the names up (`ID_UP`).
    case up = 10

    /// The arrow that scrolls the names down (`ID_DOWN`).
    case down = 11

    /// Delete, which kicks the chosen bot (`ID_DELETE`).
    case delete = 12

    /// Back (`ID_BACK`).
    case back = 13
}

extension NativeUserInterface {
    /// The place of the first name among the remove-bots menu's items, after the frame, the banner and the
    /// arrows.
    static let removeBotsNamesIndex = 5

    /// Opens the bots on the server, seven names at a time, to kick (`UI_RemoveBotsMenu` and
    /// `UI_RemoveBotsMenu_Init`, `ui_removebots.c`).
    ///
    /// ```swift
    /// try removeBotsMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func removeBotsMenu() throws(EngineError) {
        menus[.removeBots] = MenuFramework(wrapsAround: true)
        registerPictures(MenuArt.removeBots)
        removeBots = BotListState()
        let maximumClients = NativeGame.value(of: "sv_maxclients", in: information(Self.serverInformationString))
            .bytecodeInteger
        for client in 0..<max(maximumClients, 0) where Int(removeBots.count) < Self.maximumBots {
            let player = information(Self.playersString + client)
            guard NativeGame.value(of: "skill", in: player).bytecodeInteger != 0 else { continue }
            removeBots.numbers[Int(removeBots.count)] = client
            removeBots.count += 1
        }
        setRemovedBotNames()
        let count = min(Int(removeBots.count), Self.botLines)
        var background = MenuItem(type: .bitmap, name: MenuArt.inGameFrame, x: 320 - 233, y: 240 - 166)
        background.flags = .inactive
        background.bitmap.width = 466
        background.bitmap.height = 332
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "REMOVE BOTS", style: .centre, colour: Self.colourWhite)
        var items = [background, banner]
        items += botListArrows(
            up: RemoveBotsMenuItem.up.rawValue, down: RemoveBotsMenuItem.down.rawValue, callback: .removeBots)
        for line in 0..<count {
            var name = botNameItem(line, callback: .removeBots)
            name.text.string = removeBots.names[line]
            if line == 0 { name.text.colour = Self.colourWhite }
            items.append(name)
        }
        items.append(
            bottomButton(
                "menu/art/delete_0", focus: "menu/art/delete_1", identifier: RemoveBotsMenuItem.delete.rawValue,
                x: 320, callback: .removeBots))
        items.append(
            bottomButton(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: RemoveBotsMenuItem.back.rawValue, x: 192,
                callback: .removeBots))
        for item in items { try addItem(item, to: .removeBots) }
        try pushMenu(.removeBots)
    }

    /// Reads the names shown from the bots' configuration strings, each cut to 31 bytes and without colours
    /// (`UI_RemoveBotsMenu_SetBotNames`, `ui_removebots.c`).
    ///
    /// Lines past the last bot keep their old names, and the name items take the new ones.
    private mutating func setRemovedBotNames() {
        for line in 0..<Self.botLines where removeBots.base + Int32(line) < removeBots.count {
            let player = information(Self.playersString + removeBots.numbers[Int(removeBots.base) + line])
            let name = String(gameBytes: Array(NativeGame.value(of: "n", in: player).gameBytes.prefix(31)))
            removeBots.names[line] = name.withoutColourCodes
            let index = Self.removeBotsNamesIndex + line
            if menus[.removeBots]?.items.indices.contains(index) == true,
                menus[.removeBots]?.items[index].identifier == Self.firstBotName + Int32(line)
            {
                menus[.removeBots]?.items[index].text.string = removeBots.names[line]
            }
        }
    }

    /// Kicks the chosen bot, scrolls the names, chooses one or closes the menu (`UI_RemoveBotsMenu_DeleteEvent`,
    /// `UI_RemoveBotsMenu_BotEvent`, `UI_RemoveBotsMenu_UpEvent`, `UI_RemoveBotsMenu_DownEvent` and
    /// `UI_RemoveBotsMenu_BackEvent`, `ui_removebots.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menu fails.
    mutating func removeBotsMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch RemoveBotsMenuItem(rawValue: identifier) {
        case .delete:
            let client = removeBots.numbers[Int(removeBots.base + removeBots.selected)]
            try services.executeText("clientkick \(client)\n", timing: .append)
        case .back: try popMenu()
        case .up where removeBots.base > 0:
            removeBots.base -= 1
            setRemovedBotNames()
        case .down where removeBots.base + 7 < removeBots.count:
            removeBots.base += 1
            setRemovedBotNames()
        case .up, .down: break
        case nil:
            guard var items = menus[.removeBots]?.items else { return }
            Self.chooseBot(identifier, in: &items, at: Self.removeBotsNamesIndex, selected: &removeBots.selected)
            menus[.removeBots]?.items = items
        }
    }
}
