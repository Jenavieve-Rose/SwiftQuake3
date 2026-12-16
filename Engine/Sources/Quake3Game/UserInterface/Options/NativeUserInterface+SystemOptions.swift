// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The `id`s of the display, sound and network pages' own items (`ui_display.c`, `ui_sound.c`,
/// `ui_network.c`); 10 to 13 are their tabs.
enum SystemOptionItem: Int32 {
    /// The brightness slider, or the effects volume, or the data rate (`ID_BRIGHTNESS`, `ID_EFFECTSVOLUME`,
    /// `ID_RATE`).
    case first = 14

    /// The screen size slider, or the music volume, or the network page's back button (`ID_SCREENSIZE`,
    /// `ID_MUSICVOLUME`, `ID_BACK`).
    case second = 15

    /// The display page's back button, or the sound quality (`ID_BACK`, `ID_QUALITY`).
    case third = 16

    /// The sound page's back button (`ID_BACK`).
    case soundBack = 18
}

extension NativeUserInterface {
    /// The data rates the network page offers (`rate_items`, `ui_network.c`).
    static let rateNames = ["<= 28.8K", "33.6K", "56K", "ISDN", "LAN/Cable/xDSL"]

    /// The `rate` each choice sets, and the highest rate each stands for.
    static let rates: [Float] = [2500, 3000, 4000, 5000, 25000]

    /// Opens the display options (`UI_DisplayOptionsMenu` and `UI_DisplayOptionsMenu_Init`, `ui_display.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func displayOptionsMenu() throws(EngineError) {
        registerPictures(MenuArt.framesAndBack)
        try startSystemPage(.displayOptions, current: .display)
        let y = 240 - (Self.bigSize + 2)
        var brightness = optionItem(.slider, "Brightness:", 14, x: 400, y: y, menu: .systemOptions)
        brightness.slider = MenuSlider(minimum: 5, maximum: 20, value: services.variableValue("r_gamma") * 10)
        if graphics.supportsGamma == 0 { brightness.flags.insert(.grayed) }
        var size = optionItem(.slider, "Screen Size:", 15, x: 400, y: y + Self.bigSize + 2, menu: .systemOptions)
        size.slider = MenuSlider(minimum: 3, maximum: 10, value: services.variableValue("cg_viewsize") / 10)
        try finishSystemPage(.displayOptions, current: .display, items: [brightness, size], back: 16)
    }

    /// Opens the sound options (`UI_SoundOptionsMenu` and `UI_SoundOptionsMenu_Init`, `ui_sound.c`).
    ///
    /// The A3D switch is commented out in id's file and left out here too.
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func soundOptionsMenu() throws(EngineError) {
        registerPictures(MenuArt.framesAndBack)
        try startSystemPage(.soundOptions, current: .sound)
        // `240 - 1.5 * (BIGCHAR_HEIGHT + 2)` is 213 once truncated.
        let y: Int32 = 213
        var effects = optionItem(.slider, "Effects Volume:", 14, x: 400, y: y, menu: .systemOptions)
        effects.slider = MenuSlider(minimum: 0, maximum: 10, value: services.variableValue("s_volume") * 10)
        var music = optionItem(.slider, "Music Volume:", 15, x: 400, y: y + 18, menu: .systemOptions)
        music.slider = MenuSlider(minimum: 0, maximum: 10, value: services.variableValue("s_musicvolume") * 10)
        var quality = optionItem(.spinControl, "Sound Quality:", 16, x: 400, y: y + 36, menu: .systemOptions)
        quality.list.names = ["Low", "High"]
        quality.value = services.variableValue("s_compression") == 0 ? 1 : 0
        try finishSystemPage(.soundOptions, current: .sound, items: [effects, music, quality], back: 18)
    }

    /// Opens the network options (`UI_NetworkOptionsMenu` and `UI_NetworkOptionsMenu_Init`, `ui_network.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func networkOptionsMenu() throws(EngineError) {
        registerPictures(MenuArt.framesAndBack)
        try startSystemPage(.networkOptions, current: .network)
        var rate = optionItem(
            .spinControl, "Data Rate:", 14, x: 400, y: 240 - (Self.bigSize + 2), menu: .systemOptions)
        rate.list.names = Self.rateNames
        let current = Float(Int32(truncating: services.variableValue("rate")))
        rate.value = Int32(Self.rates.dropLast().firstIndex { current <= $0 } ?? 4)
        try finishSystemPage(.networkOptions, current: .network, items: [rate], back: 15)
    }

    /// Builds a system page afresh with its banner, frames and tabs.
    ///
    /// - Parameters:
    ///   - menu: The page.
    ///   - current: Its tab.
    /// - Throws: `EngineError` when an item can't be added.
    private mutating func startSystemPage(_ menu: MenuIdentifier, current: SystemTab) throws(EngineError) {
        menus[menu] = MenuFramework(wrapsAround: true, isFullscreen: true)
        for item in titleAndFrames("SYSTEM SETUP") { try addItem(item, to: menu) }
        for item in systemTabs(current: current, firstIdentifier: 10, callback: .systemOptions) {
            try addItem(item, to: menu)
        }
    }

    /// Adds a system page's options and back button, then opens it on its own tab.
    ///
    /// - Parameters:
    ///   - menu: The page.
    ///   - current: Its tab.
    ///   - items: Its options.
    ///   - back: The back button's `id`.
    /// - Throws: `EngineError` when the menu can't be opened.
    private mutating func finishSystemPage(
        _ menu: MenuIdentifier, current: SystemTab, items: [MenuItem], back: Int32
    ) throws(EngineError) {
        for item in items { try addItem(item, to: menu) }
        try addItem(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: back, callback: .systemOptions, onRight: false),
            to: menu)
        try pushSystemPage(menu, tab: current)
    }

    /// Answers an item of the display, sound or network page (`UI_DisplayOptionsMenu_Event`,
    /// `UI_SoundOptionsMenu_Event`, `UI_NetworkOptionsMenu_Event`).
    ///
    /// - Parameters:
    ///   - menu: The page.
    ///   - index: The item's place.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set or a menu opened or closed.
    mutating func systemOptionsEvent(_ menu: MenuIdentifier, _ index: Int, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let target = item(menu, index) else { return }
        let page: SystemTab = menu == .displayOptions ? .display : menu == .soundOptions ? .sound : .network
        if let tab = SystemTab(rawValue: target.identifier - 10) {
            try openSystemTab(tab, from: page)
            return
        }
        guard let identifier = SystemOptionItem(rawValue: target.identifier) else { return }
        switch (page, identifier) {
        case (.display, .first): try services.setVariableValue("r_gamma", to: target.slider.value / 10)
        case (.display, .second): try services.setVariableValue("cg_viewsize", to: target.slider.value * 10)
        case (.sound, .first): try services.setVariableValue("s_volume", to: target.slider.value / 10)
        case (.sound, .second): try services.setVariableValue("s_musicvolume", to: target.slider.value / 10)
        case (.sound, .third):
            try services.setVariableValue("s_khz", to: target.value != 0 ? 22 : 11)
            try services.setVariableValue("s_compression", to: target.value != 0 ? 0 : 1)
            try forceMenuOff()
            try services.executeText("snd_restart\n", timing: .append)
        case (.network, .first):
            let choice = Int(target.value)
            if Self.rates.indices.contains(choice) { try services.setVariableValue("rate", to: Self.rates[choice]) }
        case (.display, .third), (.sound, .soundBack), (.network, .second): try popMenu()
        default: break
        }
    }
}
