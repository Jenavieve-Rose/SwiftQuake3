// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The films the cinematics menu lists, in its order from the top; each is played from `video/<name>.RoQ`
    /// (`cinematics`, `ui_cinematics.c`).
    static let cinematicNames = [
        "idlogo", "intro", "tier1", "tier2", "tier3", "tier4", "tier5", "tier6", "tier7", "end",
    ]

    /// The cinematics menu's Back (`ID_BACK`).
    static let cinematicsBack: Int32 = 10

    /// The `id` of the first film, the others following in the order of ``cinematicNames`` (`ID_CIN_IDLOGO`).
    static let firstCinematic: Int32 = 11

    /// The place of the first film among the cinematics menu's items, after the banner and the frames.
    static let cinematicsListIndex = 3

    /// Opens the cinematics menu with the cursor on a film, as the console command `ui_cinematics` does after a
    /// film (`UI_CinematicsMenu_f`, `ui_cinematics.c`).
    ///
    /// The film is the command's first argument, from 0; one that is grayed or out of range leaves the cursor
    /// where the menu put it.
    ///
    /// ```swift
    /// case "ui_cinematics": try cinematicsMenuCommand()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func cinematicsMenuCommand() throws(EngineError) {
        let film = Int(services.argument(1).bytecodeInteger)
        try cinematicsMenu()
        let index = film + Self.cinematicsListIndex
        if let count = menus[.cinematics]?.items.count, (0..<count).contains(index) {
            try setCursor(of: .cinematics, to: index)
        }
    }

    /// Opens the list of films, the tiers' grayed until their films have been seen (`UI_CinematicsMenu` and
    /// `UI_CinematicsMenu_Init`, `ui_cinematics.c`).
    ///
    /// The demo version grays the introduction.
    ///
    /// ```swift
    /// try cinematicsMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func cinematicsMenu() throws(EngineError) {
        registerPictures(MenuArt.backAndFrames)
        menus[.cinematics] = MenuFramework(isFullscreen: true)
        var items = titleAndFrames("CINEMATICS")
        let titles = ["ID LOGO", "INTRO"] + (1...7).map { "Tier \($0)" } + ["END"]
        for (index, title) in titles.enumerated() {
            var item = MenuItem(type: .proportionalText, x: 320, y: 100 + Int32(index) * 30)
            item.flags = [.centreJustify, .pulseIfFocus]
            item.identifier = Self.firstCinematic + Int32(index)
            item.callback = .cinematics
            item.text = MenuText(string: title, style: .centre, colour: Self.colourRed)
            let isGrayed =
                switch index {
                case 0: false
                case 1: isDemoVersion
                case 9: !canShowTierVideo(8)
                default: !canShowTierVideo(Int32(index - 1))
                }
            if isGrayed { item.flags.insert(.grayed) }
            items.append(item)
        }
        items.append(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: Self.cinematicsBack, callback: .cinematics,
                onRight: false))
        for item in items { try addItem(item, to: .cinematics) }
        try pushMenu(.cinematics)
    }

    /// Plays the chosen film after leaving any game, setting `nextmap` to come back to this menu, or closes the
    /// menu on Back (`UI_CinematicsMenu_Event` and `UI_CinematicsMenu_BackEvent`, `ui_cinematics.c`).
    ///
    /// The commands are only queued; the client plays the film. The demo version plays its own ending.
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when setting the variable, queuing the commands or closing the menu fails.
    mutating func cinematicsMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        if identifier == Self.cinematicsBack {
            try popMenu()
            return
        }
        let film = Int(identifier - Self.firstCinematic)
        guard Self.cinematicNames.indices.contains(film) else { return }
        try services.setVariable("nextmap", to: "ui_cinematics \(film)")
        if isDemoVersion, film == Self.cinematicNames.count - 1 {
            try services.executeText("disconnect; cinematic demoEnd.RoQ 1\n", timing: .append)
        } else {
            try services.executeText("disconnect; cinematic \(Self.cinematicNames[film]).RoQ\n", timing: .append)
        }
    }
}
