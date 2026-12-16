// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The add-bots menu's buttons and arrows, as their `id`s in `ui_addbots.c`.
///
/// The names have `id`s from ``NativeUserInterface/firstBotName``; the spin controls have no callback.
///
/// ```swift
/// let item = AddBotsMenuItem(rawValue: 11)  // .go
/// ```
enum AddBotsMenuItem: Int32 {
    /// Back (`ID_BACK`).
    case back = 10

    /// Accept, which adds the chosen bot (`ID_GO`).
    case go = 11

    /// The arrow that scrolls the names up (`ID_UP`).
    case up = 13

    /// The arrow that scrolls the names down (`ID_DOWN`).
    case down = 14
}

extension NativeUserInterface {
    /// The most bots a list holds (`MAX_BOTS`).
    static let maximumBots = 1024

    /// The names a bot list shows at once.
    static let botLines = 7

    /// The `id` of the first name shown; the others follow (`ID_BOTNAME0`).
    static let firstBotName: Int32 = 20

    /// The place of the first name among the add-bots menu's items, after the arrows.
    static let addBotsNamesIndex = 3

    /// The bots' skills, the add-bots menu's spin control (`skillNames`).
    static let botSkills = ["I Can Win", "Bring It On", "Hurt Me Plenty", "Hardcore", "Nightmare!"]

    /// Opens the bots to add to the server, seven names at a time (`UI_AddBotsMenu` and `UI_AddBotsMenu_Init`,
    /// `ui_addbots.c`).
    ///
    /// The skill starts at `g_spSkill`'s; the team is grayed and `Free` outside team games.
    ///
    /// ```swift
    /// try addBotsMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func addBotsMenu() throws(EngineError) {
        let gameType = NativeGame.value(of: "g_gametype", in: information(Self.serverInformationString))
            .bytecodeInteger
        menus[.addBots] = MenuFramework(draw: .addBots, wrapsAround: true)
        registerPictures(MenuArt.addBots)
        addBots = BotListState(count: Int32(gameInformation.bots.count), delay: 1000)
        let count = min(Int(addBots.count), Self.botLines)
        var items = botListArrows(
            up: AddBotsMenuItem.up.rawValue, down: AddBotsMenuItem.down.rawValue, callback: .addBots)
        for line in 0..<count {
            items.append(botNameItem(line, callback: .addBots))
        }
        var y = 120 + Int32(count) * 20 + 12
        var skill = MenuItem(type: .spinControl, name: "Skill:", x: 320, y: y)
        skill.flags = [.pulseIfFocus, .smallFont]
        skill.list.names = Self.botSkills
        skill.value = min(max(Int32(truncating: services.variableValue("g_spSkill")) - 1, 0), 4)
        y += Self.smallHeight
        var team = MenuItem(type: .spinControl, name: "Team: ", x: 320, y: y)
        if gameType >= GameType.team.rawValue {
            team.flags = [.pulseIfFocus, .smallFont]
            team.list.names = ["Red", "Blue"]
        } else {
            team.flags = .grayed
            team.list.names = ["Free"]
        }
        let go = bottomButton(
            "menu/art/accept_0", focus: "menu/art/accept_1", identifier: AddBotsMenuItem.go.rawValue, x: 320,
            callback: .addBots)
        let back = bottomButton(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: AddBotsMenuItem.back.rawValue, x: 192,
            callback: .addBots)
        let sorted = (0..<addBots.count).sorted { first, second in
            botName(number: first).compareIgnoringCase(botName(number: second)) == .orderedAscending
        }
        addBots.numbers.replaceSubrange(0..<sorted.count, with: sorted)
        if count > 0 { items[Self.addBotsNamesIndex].text.colour = Self.colourWhite }
        setBotNames(of: &items, at: Self.addBotsNamesIndex)
        for item in items + [skill, team, go, back] { try addItem(item, to: .addBots) }
        try pushMenu(.addBots)
    }

    /// Returns the name of a bot in the arena files, or the empty string after a warning for a number out of
    /// range (`Info_ValueForKey` of `UI_GetBotInfoByNumber`).
    ///
    /// - Parameter number: The bot's place in the files.
    /// - Returns: The name.
    private func botName(number: Int32) -> String {
        botInformation(number: number)?.value(forKey: "name") ?? ""
    }

    /// Puts the seven names from the first one shown into the state and the name items
    /// (`UI_AddBotsMenu_SetBotNames`, `ui_addbots.c`).
    ///
    /// All seven are read, even past the last bot, as id reads them, so a short list warns of bot 0 when there
    /// are no bots.
    ///
    /// - Parameters:
    ///   - items: The menu's items, whose name items change.
    ///   - start: The place of the first name among `items`.
    private mutating func setBotNames(of items: inout [MenuItem], at start: Int) {
        var state = addBots
        for line in 0..<Self.botLines {
            let name = botName(number: state.numbers[Int(state.base) + line])
            state.names[line] = String(gameBytes: Array(name.gameBytes.prefix(31)))
            if start + line < items.count, items[start + line].identifier == Self.firstBotName + Int32(line) {
                items[start + line].text.string = state.names[line]
            }
        }
        addBots = state
    }

    /// Returns the frame of a bot list's arrows and the two arrows over it.
    ///
    /// ```swift
    /// items += botListArrows(
    ///     up: RemoveBotsMenuItem.up.rawValue, down: RemoveBotsMenuItem.down.rawValue, callback: .removeBots)
    /// ```
    ///
    /// - Parameters:
    ///   - up: The up arrow's `id`.
    ///   - down: The down arrow's `id`.
    ///   - callback: The menu's callback.
    /// - Returns: The frame, the up arrow and the down arrow.
    func botListArrows(up: Int32, down: Int32, callback: MenuCallback) -> [MenuItem] {
        var arrows = MenuItem(type: .bitmap, name: "menu/art/arrows_vert_0", x: 200, y: 128)
        arrows.flags = .inactive
        arrows.bitmap.width = 64
        arrows.bitmap.height = 128
        var result = [arrows]
        for (identifier, focus, y) in [
            (up, "menu/art/arrows_vert_top", Int32(128)), (down, "menu/art/arrows_vert_bot", Int32(128 + 64)),
        ] {
            var arrow = MenuItem(type: .bitmap, x: 200, y: y)
            arrow.flags = [.leftJustify, .pulseIfFocus]
            arrow.identifier = identifier
            arrow.callback = callback
            arrow.bitmap.width = 64
            arrow.bitmap.height = 64
            arrow.bitmap.focusPicture = focus
            result.append(arrow)
        }
        return result
    }

    /// Returns one of a bot list's names: small orange text from its left, its text set later.
    ///
    /// ```swift
    /// items.append(botNameItem(line, callback: .removeBots))
    /// ```
    ///
    /// - Parameters:
    ///   - line: The name's line, from 0.
    ///   - callback: The menu's callback.
    /// - Returns: The item.
    func botNameItem(_ line: Int, callback: MenuCallback) -> MenuItem {
        var item = MenuItem(type: .proportionalText, x: 320 - 56, y: 120 + Int32(line) * 20)
        item.flags = [.leftJustify, .pulseIfFocus]
        item.identifier = Self.firstBotName + Int32(line)
        item.callback = callback
        item.text = MenuText(string: "", style: .smallFont, colour: Self.colourOrange)
        return item
    }

    /// Returns a 128 by 64 button from its left on the bot menus' bottom row.
    ///
    /// ```swift
    /// let back = bottomButton(
    ///     "menu/art/back_0", focus: "menu/art/back_1", identifier: RemoveBotsMenuItem.back.rawValue, x: 192,
    ///     callback: .removeBots)
    /// ```
    ///
    /// - Parameters:
    ///   - picture: The button's picture.
    ///   - focus: Its picture with the cursor.
    ///   - identifier: Its `id`.
    ///   - x: Its left, in the layout.
    ///   - callback: The menu's callback.
    /// - Returns: The item.
    func bottomButton(
        _ picture: String, focus: String, identifier: Int32, x: Int32, callback: MenuCallback
    ) -> MenuItem {
        var item = MenuItem(type: .bitmap, name: picture, x: x, y: 256 + 128 - 64)
        item.flags = [.leftJustify, .pulseIfFocus]
        item.identifier = identifier
        item.callback = callback
        item.bitmap.width = 128
        item.bitmap.height = 64
        item.bitmap.focusPicture = focus
        return item
    }

    /// Draws the banner and the frame, then the items (`UI_AddBotsMenu_Draw`, `ui_addbots.c`).
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawAddBotsMenu() throws(EngineError) {
        drawBannerString(x: 320, y: 16, text: "ADD BOTS", style: .centre, colour: Self.colourWhite)
        drawNamedPicture(x: 320 - 233, y: 240 - 166, width: 466, height: 332, name: MenuArt.inGameFrame)
        try drawItems(of: .addBots)
    }

    /// Adds the chosen bot, scrolls the names, chooses one or closes the menu (`UI_AddBotsMenu_FightEvent`,
    /// `UI_AddBotsMenu_BotEvent`, `UI_AddBotsMenu_UpEvent`, `UI_AddBotsMenu_DownEvent` and
    /// `UI_AddBotsMenu_BackEvent`, `ui_addbots.c`).
    ///
    /// Each bot added joins 1.5 seconds after the one before.
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menu fails.
    mutating func addBotsMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, var items = menus[.addBots]?.items else { return }
        let count = min(Int(addBots.count), Self.botLines)
        switch AddBotsMenuItem(rawValue: identifier) {
        case .go:
            let skill = items[Self.addBotsNamesIndex + count]
            let team = items[Self.addBotsNamesIndex + count + 1]
            let teamName = team.list.names.indices.contains(Int(team.value)) ? team.list.names[Int(team.value)] : ""
            let name = addBots.names[Int(addBots.selected)]
            try services.executeText(
                "addbot \(name) \(skill.value + 1) \(teamName) \(addBots.delay)\n", timing: .append)
            addBots.delay += 1500
            return
        case .back:
            try popMenu()
            return
        case .up where addBots.base > 0: addBots.base -= 1
        case .down where addBots.base + 7 < addBots.count: addBots.base += 1
        case .up, .down: return
        case nil:
            Self.chooseBot(identifier, in: &items, at: Self.addBotsNamesIndex, selected: &addBots.selected)
            menus[.addBots]?.items = items
            return
        }
        setBotNames(of: &items, at: Self.addBotsNamesIndex)
        menus[.addBots]?.items = items
    }

    /// Makes the chosen name orange again and the newly chosen one white (`UI_AddBotsMenu_BotEvent`,
    /// `ui_addbots.c`, and `UI_RemoveBotsMenu_BotEvent`, `ui_removebots.c`).
    ///
    /// ```swift
    /// Self.chooseBot(identifier, in: &items, at: Self.removeBotsNamesIndex, selected: &removeBots.selected)
    /// ```
    ///
    /// - Parameters:
    ///   - identifier: The chosen name's `id`.
    ///   - items: The menu's items.
    ///   - start: The place of the first name among `items`.
    ///   - selected: The chosen line, which changes.
    static func chooseBot(_ identifier: Int32, in items: inout [MenuItem], at start: Int, selected: inout Int32) {
        let line = identifier - Self.firstBotName
        guard (0..<Int32(Self.botLines)).contains(line) else { return }
        if items.indices.contains(start + Int(selected)) {
            items[start + Int(selected)].text.colour = Self.colourOrange
        }
        selected = line
        if items.indices.contains(start + Int(line)) { items[start + Int(line)].text.colour = Self.colourWhite }
    }
}
