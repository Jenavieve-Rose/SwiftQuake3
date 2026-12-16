// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

extension NativeUserInterface {
    /// The bots the bot select menu shows on a page (`MAX_MODELSPERPAGE`).
    static let botsPerPage = 16

    /// The place of the bot select menu's frame of arrows, after the banner and the bots' pictures, buttons
    /// and names; the left arrow follows, then the right.
    static let botSelectArrowsIndex = 49

    /// Opens the grid of bots for a slot of the server options, on the page of the slot's bot
    /// (`UI_BotSelectMenu` and `UI_BotSelectMenu_Init`, `ui_startserver.c`).
    ///
    /// ```swift
    /// try botSelectMenu(serverOptions.playerNames[slot])
    /// ```
    ///
    /// - Parameter bot: The slot's bot, chosen to start with; the first bot when it isn't found.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func botSelectMenu(_ bot: String) throws(EngineError) {
        botSelect = BotSelectState()
        menus[.botSelect] = MenuFramework(wrapsAround: true, isFullscreen: true)
        registerPictures(MenuArt.botSelect)
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "SELECT BOT", style: .centre, colour: Self.colourWhite)
        var items = [banner]
        for slot in 0..<Self.botsPerPage {
            let x = 180 + Int32(slot % 4) * (64 + 6)
            let y = 80 + Int32(slot / 4) * (64 + Self.smallHeight + 6)
            var picture = MenuItem(type: .bitmap, name: "", x: x, y: y)
            picture.flags = [.leftJustify, .inactive]
            picture.bitmap.width = 64
            picture.bitmap.height = 64
            picture.bitmap.focusPicture = "menu/art/opponents_selected"
            picture.bitmap.focusColour = Self.colourRed
            var button = MenuItem(type: .bitmap, x: x - 16, y: y - 16)
            button.flags = [.leftJustify, .noDefaultInitialisation, .pulseIfFocus]
            button.callback = .botSelectBot
            button.identifier = Int32(slot)
            (button.left, button.top, button.right, button.bottom) = (x, y, x + 64, y + 64)
            button.bitmap.width = 128
            button.bitmap.height = 128
            button.bitmap.focusPicture = "menu/art/opponents_select"
            button.bitmap.focusColour = Self.colourRed
            var name = MenuItem(type: .text, x: x + 32, y: y + 64)
            name.flags = .smallFont
            name.text = MenuText(string: "", style: [.centre, .smallFont], colour: Self.colourOrange)
            items += [picture, button, name]
        }
        var arrows = MenuItem(type: .bitmap, name: "menu/art/gs_arrows_0", x: 260, y: 440)
        arrows.flags = .inactive
        arrows.bitmap.width = 128
        arrows.bitmap.height = 32
        items.append(arrows)
        for (callback, focus, x) in [
            (MenuCallback.botSelectLeft, "menu/art/gs_arrows_l", Int32(260)),
            (.botSelectRight, "menu/art/gs_arrows_r", 321),
        ] {
            var arrow = MenuItem(type: .bitmap, x: x, y: 440)
            arrow.flags = [.leftJustify, .pulseIfFocus]
            arrow.callback = callback
            arrow.bitmap.width = 64
            arrow.bitmap.height = 32
            arrow.bitmap.focusPicture = focus
            items.append(arrow)
        }
        items.append(
            button("menu/art/back_0", focus: "menu/art/back_1", identifier: 0, callback: .botSelectBack, onRight: false)
        )
        items.append(
            button(
                "menu/art/accept_0", focus: "menu/art/accept_1", identifier: 0, callback: .botSelectAccept,
                onRight: true))
        for item in items { try addItem(item, to: .botSelect) }
        buildBotSelectList()
        chooseDefaultBot(bot)
        botSelect.page = botSelect.selectedModel / Int32(Self.botsPerPage)
        updateBotSelectGrid()
        try pushMenu(.botSelect)
    }

    /// Numbers the bots and sorts them by name, as the bytecode's `qsort` orders them
    /// (`UI_BotSelectMenu_BuildList`, `ui_startserver.c`).
    private mutating func buildBotSelectList() {
        let count = Int32(gameInformation.bots.count)
        botSelect.page = 0
        botSelect.botCount = count
        botSelect.pageCount = (count + Int32(Self.botsPerPage) - 1) / Int32(Self.botsPerPage)
        var numbers = Array(0..<count)
        let names = numbers.map { botInformation(number: $0)?.value(forKey: "name") ?? "" }
        QVMLibrary.sort(&numbers, count: numbers.count) { names[Int($0)].compareIgnoringCase(names[Int($1)]).rawValue }
        botSelect.sortedNumbers = numbers
    }

    /// Chooses the bot with a name, in any case, or the first when none has it (`UI_BotSelectMenu_Default`,
    /// `ui_startserver.c`).
    ///
    /// - Parameter bot: The name.
    private mutating func chooseDefaultBot(_ bot: String) {
        let numbers = botSelect.sortedNumbers
        let number = (0..<botSelect.botCount).first {
            (botInformation(number: $0)?.value(forKey: "name") ?? "").matchesIgnoringCase(bot)
        }
        botSelect.selectedModel = number.flatMap { number in numbers.firstIndex(of: number).map(Int32.init) } ?? 0
    }

    /// Shows the page's bots, red when a slot already has them, highlights the chosen one and turns the arrows
    /// on or off (`UI_BotSelectMenu_UpdateGrid`, `ui_startserver.c`).
    mutating func updateBotSelectGrid() {
        guard var items = menus[.botSelect]?.items, items.count > Self.botSelectArrowsIndex + 2 else { return }
        var number = Int(botSelect.page) * Self.botsPerPage
        for slot in 0..<Self.botsPerPage {
            let picture = 1 + slot * 3
            if number < Int(botSelect.botCount) {
                let information = botInformation(number: botSelect.sortedNumbers[number])
                botSelect.icons[slot] = playerIcon(information?.value(forKey: "model") ?? "")
                let name = String(gameBytes: Array((information?.value(forKey: "name") ?? "").gameBytes.prefix(15)))
                botSelect.names[slot] = name.withoutColourCodes
                items[picture].name = botSelect.icons[slot]
                items[picture + 2].text.colour =
                    isBotSelected(botSelect.names[slot]) ? Self.colourRed : Self.colourOrange
                items[picture + 1].flags.remove(.inactive)
            } else {
                items[picture].name = nil
                items[picture + 1].flags.insert(.inactive)
                botSelect.names[slot] = ""
            }
            items[picture + 2].text.string = botSelect.names[slot]
            items[picture].flags.remove(.highlight)
            items[picture].bitmap.shader = 0
            items[picture + 1].flags.insert(.pulseIfFocus)
            number += 1
        }
        let chosen = 1 + Int(botSelect.selectedModel) % Self.botsPerPage * 3
        items[chosen].flags.insert(.highlight)
        items[chosen + 1].flags.remove(.pulseIfFocus)
        let (left, right) = (Self.botSelectArrowsIndex + 1, Self.botSelectArrowsIndex + 2)
        if botSelect.pageCount > 1 {
            if botSelect.page > 0 { items[left].flags.remove(.inactive) } else { items[left].flags.insert(.inactive) }
            if botSelect.page < botSelect.pageCount - 1 {
                items[right].flags.remove(.inactive)
            } else {
                items[right].flags.insert(.inactive)
            }
        } else {
            items[left].flags.insert(.inactive)
            items[right].flags.insert(.inactive)
        }
        menus[.botSelect]?.items = items
    }

    /// Turns the page, chooses a bot, or closes the menu, passing the chosen bot to the server options
    /// (`UI_BotSelectMenu_LeftEvent`, `UI_BotSelectMenu_RightEvent`, `UI_BotSelectMenu_BotEvent`,
    /// `UI_BotSelectMenu_BackEvent` and `UI_BotSelectMenu_SelectEvent`, `ui_startserver.c`).
    ///
    /// Turning the page chooses its first bot.
    ///
    /// - Parameters:
    ///   - callback: Which control's callback it is.
    ///   - identifier: The control's `id`: the bot's place on the page for a bot.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the menu can't be closed.
    mutating func botSelectEvent(_ callback: MenuCallback, _ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch callback {
        case .botSelectLeft where botSelect.page > 0:
            botSelect.page -= 1
            botSelect.selectedModel = botSelect.page * Int32(Self.botsPerPage)
            updateBotSelectGrid()
        case .botSelectRight where botSelect.page < botSelect.pageCount - 1:
            botSelect.page += 1
            botSelect.selectedModel = botSelect.page * Int32(Self.botsPerPage)
            updateBotSelectGrid()
        case .botSelectBot:
            guard var items = menus[.botSelect]?.items, (0..<Int32(Self.botsPerPage)).contains(identifier) else {
                return
            }
            for slot in 0..<Self.botsPerPage {
                items[1 + slot * 3].flags.remove(.highlight)
                items[2 + slot * 3].flags.insert(.pulseIfFocus)
            }
            items[1 + Int(identifier) * 3].flags.insert(.highlight)
            items[2 + Int(identifier) * 3].flags.remove(.pulseIfFocus)
            menus[.botSelect]?.items = items
            botSelect.selectedModel = botSelect.page * Int32(Self.botsPerPage) + identifier
        case .botSelectBack: try popMenu()
        case .botSelectAccept:
            try popMenu()
            serverOptions.isNewBot = true
            serverOptions.newBotName = botSelect.names[Int(botSelect.selectedModel) % Self.botsPerPage]
        default: break
        }
    }
}
