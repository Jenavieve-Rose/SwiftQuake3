// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The game options' items, as their `id`s in `ui_preferences.c`.
enum PreferencesItem: Int32 {
    /// The crosshair, which a click moves to the next (`ID_CROSSHAIR`).
    case crosshair = 127

    /// Items drawn as sprites (`ID_SIMPLEITEMS`).
    case simpleItems = 128

    /// The sky drawn whole, `r_fastsky` off (`ID_HIGHQUALITYSKY`).
    case highQualitySky = 129

    /// Brass thrown out by guns (`ID_EJECTINGBRASS`).
    case ejectingBrass = 130

    /// Marks on walls (`ID_WALLMARKS`).
    case wallMarks = 131

    /// Dynamic lights (`ID_DYNAMICLIGHTS`).
    case dynamicLights = 132

    /// The name of the player under the crosshair (`ID_IDENTIFYTARGET`).
    case identifyTarget = 133

    /// `r_finish` (`ID_SYNCEVERYFRAME`).
    case syncEveryFrame = 134

    /// Every player drawn with the player's own model (`ID_FORCEMODEL`).
    case forceModel = 135

    /// Where the team overlay goes (`ID_DRAWTEAMOVERLAY`).
    case drawTeamOverlay = 136

    /// Downloads from servers (`ID_ALLOWDOWNLOAD`).
    case allowDownload = 137

    /// Back (`ID_BACK`).
    case back = 138
}

extension NativeUserInterface {
    /// Where the options' values start across (`PREFERENCES_X_POS`).
    static let preferencesX: Int32 = 360

    /// The crosshairs to choose from (`NUM_CROSSHAIRS`).
    static let crosshairCount: Int32 = 10

    /// The radio buttons from the top, with their labels and the gap below each, after the crosshair.
    static let preferencesSwitches: [(PreferencesItem, String, Int32)] = [
        (.simpleItems, "Simple Items:", 16), (.wallMarks, "Marks on Walls:", 18),
        (.ejectingBrass, "Ejecting Brass:", 18), (.dynamicLights, "Dynamic Lights:", 18),
        (.identifyTarget, "Identify Target:", 18), (.highQualitySky, "High Quality Sky:", 18),
        (.syncEveryFrame, "Sync Every Frame:", 18), (.forceModel, "Force Player Models:", 18),
    ]

    /// Opens the game options (`UI_PreferencesMenu` and `Preferences_MenuInit`, `ui_preferences.c`).
    ///
    /// When `ui_extendedOptions` is 1, Sync Every Frame is left out and the rows below it move up (D-24).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func preferencesMenu() throws(EngineError) {
        cachePreferencesMenu()
        menus[.preferences] = MenuFramework(wrapsAround: true, isFullscreen: true)
        for item in titleAndFrames("GAME OPTIONS") { try addItem(item, to: .preferences) }
        var y: Int32 = 144
        var crosshair = MenuItem(type: .text, name: "Crosshair:", x: Self.preferencesX, y: y)
        crosshair.flags = [.pulseIfFocus, .smallFont, .noDefaultInitialisation, .ownerDraw]
        crosshair.callback = .preferences
        crosshair.ownerDraw = .crosshair
        crosshair.identifier = PreferencesItem.crosshair.rawValue
        crosshair.top = y - 4
        crosshair.bottom = y + 20
        crosshair.left = Self.preferencesX - Int32("Crosshair:".gameBytes.count + 1) * Self.smallWidth
        crosshair.right = Self.preferencesX + 48
        try addItem(crosshair, to: .preferences)
        y += Self.bigSize + 2 + 4
        // r_finish does nothing on Metal, so the port's game options leave it out (D-24).
        let switches = Self.preferencesSwitches.filter { !showsExtendedOptions || $0.0 != .syncEveryFrame }
        for (identifier, name, gap) in switches {
            try addItem(optionItem(.radioButton, name, identifier.rawValue, y: y, menu: .preferences), to: .preferences)
            y += gap
        }
        var overlay = optionItem(
            .spinControl, "Draw Team Overlay:", PreferencesItem.drawTeamOverlay.rawValue, y: y, menu: .preferences)
        overlay.list.names = ["off", "upper right", "lower right", "lower left"]
        try addItem(overlay, to: .preferences)
        y += Self.bigSize + 2
        try addItem(
            optionItem(
                .radioButton, "Automatic Downloading:", PreferencesItem.allowDownload.rawValue, y: y,
                menu: .preferences),
            to: .preferences)
        try addItem(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: PreferencesItem.back.rawValue,
                callback: .preferences, onRight: false),
            to: .preferences)
        setPreferencesItems()
        try pushMenu(.preferences)
    }

    /// Returns an option of the options menus: a small widget with its label to the left of `x`, that pulses
    /// with the cursor.
    ///
    /// - Parameters:
    ///   - type: The widget.
    ///   - name: Its label.
    ///   - identifier: Its `id`.
    ///   - x: Where its value starts across.
    ///   - y: Its top.
    ///   - menu: The menu, whose callback it calls.
    /// - Returns: The item.
    func optionItem(
        _ type: MenuItemType, _ name: String, _ identifier: Int32, x: Int32 = NativeUserInterface.preferencesX,
        y: Int32,
        menu: MenuCallback
    ) -> MenuItem {
        var item = MenuItem(type: type, name: name, x: x, y: y)
        item.flags = [.pulseIfFocus, .smallFont]
        item.callback = menu
        item.identifier = identifier
        return item
    }

    /// Sets the options from their variables (`Preferences_SetMenuItems`, `ui_preferences.c`).
    private mutating func setPreferencesItems() {
        func isOn(_ name: String) -> Int32 { services.variableValue(name) != 0 ? 1 : 0 }
        let values: [PreferencesItem: Int32] = [
            .crosshair: Int32(truncating: services.variableValue("cg_drawCrosshair")) % Self.crosshairCount,
            .simpleItems: isOn("cg_simpleItems"), .ejectingBrass: isOn("cg_brassTime"), .wallMarks: isOn("cg_marks"),
            .identifyTarget: isOn("cg_drawCrosshairNames"), .dynamicLights: isOn("r_dynamiclight"),
            .highQualitySky: services.variableValue("r_fastsky") == 0 ? 1 : 0, .syncEveryFrame: isOn("r_finish"),
            .forceModel: isOn("cg_forcemodel"),
            .drawTeamOverlay: Int32(truncating: min(max(services.variableValue("cg_drawTeamOverlay"), 0), 3)),
            .allowDownload: isOn("cl_allowDownload"),
        ]
        for index in menus[.preferences]?.items.indices ?? 0..<0 {
            guard let identifier = item(.preferences, index).flatMap({ PreferencesItem(rawValue: $0.identifier) }),
                let value = values[identifier]
            else { continue }
            menus[.preferences]?.items[index].value = value
        }
    }

    /// Stores an option's new value in its variable, or closes the menu (`Preferences_Event`,
    /// `ui_preferences.c`).
    ///
    /// The crosshair moves to the next when chosen; the other widgets have changed their value already.
    ///
    /// - Parameters:
    ///   - index: The item's place.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set or the menu closed.
    mutating func preferencesEvent(_ index: Int, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let target = item(.preferences, index),
            let identifier = PreferencesItem(rawValue: target.identifier)
        else { return }
        let value = Float(target.value)
        switch identifier {
        case .crosshair:
            var next = target.value + 1
            if next == Self.crosshairCount { next = 0 }
            menus[.preferences]?.items[index].value = next
            try services.setVariableValue("cg_drawCrosshair", to: Float(next))
        case .simpleItems: try services.setVariableValue("cg_simpleItems", to: value)
        case .highQualitySky: try services.setVariableValue("r_fastsky", to: target.value == 0 ? 1 : 0)
        case .ejectingBrass:
            if target.value != 0 {
                services.resetVariable("cg_brassTime")
            } else {
                try services.setVariableValue("cg_brassTime", to: 0)
            }
        case .wallMarks: try services.setVariableValue("cg_marks", to: value)
        case .dynamicLights: try services.setVariableValue("r_dynamiclight", to: value)
        case .identifyTarget: try services.setVariableValue("cg_drawCrosshairNames", to: value)
        case .syncEveryFrame: try services.setVariableValue("r_finish", to: value)
        case .forceModel: try services.setVariableValue("cg_forcemodel", to: value)
        case .drawTeamOverlay: try services.setVariableValue("cg_drawTeamOverlay", to: value)
        case .allowDownload:
            try services.setVariableValue("cl_allowDownload", to: value)
            try services.setVariableValue("sv_allowDownload", to: value)
        case .back: try popMenu()
        }
    }

    /// Draws the crosshair option: its bar and cursor with the cursor on it, its label, and the crosshair
    /// unless it is none (`Crosshair_Draw`, `ui_preferences.c`).
    ///
    /// - Parameters:
    ///   - item: The crosshair item.
    ///   - hasFocus: Whether it has the cursor.
    func drawCrosshair(_ item: MenuItem, hasFocus: Bool) {
        var style: TextStyle = .smallFont
        let colour: SIMD4<Float>
        if item.flags.contains(.grayed) {
            colour = Self.textDisabled
        } else if hasFocus {
            colour = Self.textHighlight
            style.insert(.pulse)
        } else if item.flags.contains(.blink) {
            colour = Self.textHighlight
            style.insert(.blink)
        } else {
            colour = Self.textNormal
        }
        if hasFocus {
            fillRectangle(
                x: Float(item.left), y: Float(item.top), width: Float(item.right - item.left + 1),
                height: Float(item.bottom - item.top + 1), colour: Self.listBar)
            drawCharacter(x: item.x, y: item.y, character: 13, style: [.centre, .blink, .smallFont], colour: colour)
        }
        drawString(
            x: item.x - Self.smallWidth, y: item.y, text: item.name ?? "", style: style.union(.right), colour: colour)
        guard item.value != 0 else { return }
        let shader =
            preferencesCrosshairs.indices.contains(Int(item.value)) ? preferencesCrosshairs[Int(item.value)] : 0
        drawHandlePicture(
            x: Float(item.x + Self.smallWidth), y: Float(item.y - 4), width: 24, height: 24, shader: shader)
    }
}
