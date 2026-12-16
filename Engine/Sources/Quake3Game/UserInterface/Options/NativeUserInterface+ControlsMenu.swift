// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The `id`s of the controls after the tabs, in the order they are added (`Controls_MenuInit`); below 34 a
    /// command of ``ControlBinding/all``, otherwise a ``ControlSetting``.
    static let controlOrder: [Int32] = [
        38, 41, 35, 12, 13, 14, 34, 15, 16, 39, 40, 36, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 26, 28, 27, 37, 17, 18, 19, 20,
        21, 22, 23, 24, 25, 0, 1, 29, 30, 31, 32, 33,
    ]

    /// The `id`s of each group's controls, top to bottom: move, look, shoot and misc (`g_controls`).
    static let controlGroups: [[Int32]] = [
        [36, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11], [38, 41, 35, 12, 13, 14, 34, 15, 16, 39, 40],
        [26, 28, 27, 37, 17, 18, 19, 20, 21, 22, 23, 24, 25], [0, 1, 29, 30, 31, 32, 33],
    ]

    /// The place of the first control; the controls follow in ``controlOrder``.
    static let firstControl = 9

    /// The place of the player's name.
    static let controlsName = 4

    /// The places of the group tabs, in group order: move, look, shoot, misc.
    static let controlTabs = [6, 5, 7, 8]

    /// The variables the controls set, whose defaults id reads when the menu opens (`g_configcvars`).
    static let controlVariables = [
        "cl_run", "m_pitch", "cg_autoswitch", "sensitivity", "in_joystick", "joy_threshold", "m_filter", "cl_freelook",
    ]

    /// Opens the controls on the look group (`UI_ControlsMenu` and `Controls_MenuInit`, `ui_controls2.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func controlsMenu() throws(EngineError) {
        controls = ControlsState()
        registerPictures(MenuArt.backAndFrames)
        menus[.controls] = MenuFramework(key: .controls, wrapsAround: true, isFullscreen: true)
        var items = titleAndFrames("CONTROLS", flags: .leftJustify)
        items[0].flags = [.centreJustify]
        var player = MenuItem(type: .bitmap, x: 400, y: -40)
        player.flags = [.inactive]
        player.ownerDraw = .controlsPlayer
        player.bitmap.width = 32 * 10
        player.bitmap.height = 56 * 10
        var name = MenuItem(type: .proportionalText, x: 320, y: 440)
        name.flags = [.centreJustify, .inactive]
        name.text = MenuText(string: "", style: .centre, colour: Self.textNormal)
        items += [player, name]
        let height = NativeClientGame.proportionalHeight
        for (identifier, title, y) in [
            (101, "LOOK", 240 - 2 * height), (100, "MOVE", 240 - height), (102, "SHOOT", 240),
            (103, "MISC", 240 + height),
        ] as [(Int32, String, Int32)] {
            var tab = MenuItem(type: .proportionalText, x: 152, y: y)
            tab.flags = [.rightJustify, .pulseIfFocus]
            tab.identifier = identifier
            tab.callback = .controls
            tab.text = MenuText(string: title, style: .right, colour: Self.colourRed)
            items.append(tab)
        }
        for identifier in Self.controlOrder { items.append(controlItem(identifier)) }
        items.append(
            button("menu/art/back_0", focus: "menu/art/back_1", identifier: 105, callback: .controls, onRight: false))
        for item in items { try addItem(item, to: .controls) }
        let playerName = String(gameBytes: Array(services.variableText("name").gameBytes.prefix(15)))
        menus[.controls]?.items[Self.controlsName].text.string = playerName.withoutColourCodes
        try readControlVariables()
        readControls()
        var model = PlayerModel()
        try setPlayerModel(&model, to: variableText("model"))
        controls.player = model
        updateControlsModel(.idle)
        for item in GameItem.all.dropFirst() where item.kind == .weapon {
            _ = services.registerModel(item.models.first ?? "")
        }
        controls.section = 1
        updateControls()
        try pushMenu(.controls)
    }

    /// Returns a control, hidden and greyed out until its group shows.
    ///
    /// - Parameter identifier: Its `id`.
    /// - Returns: A key binding, a switch or a slider.
    private func controlItem(_ identifier: Int32) -> MenuItem {
        guard let setting = ControlSetting(rawValue: identifier) else {
            var action = MenuItem(type: .action, x: 0, y: 0)
            action.flags = [.leftJustify, identifier == 14 ? .highlightIfFocus : .pulseIfFocus, .grayed, .hidden]
            action.identifier = identifier
            action.callback = .controlBinding
            action.ownerDraw = .keyBinding
            return action
        }
        let isSlider = setting == .mouseSpeed || setting == .joystickThreshold
        var item = MenuItem(type: isSlider ? .slider : .radioButton, name: setting.label, x: 320, y: 0)
        item.flags = [.smallFont]
        item.identifier = identifier
        item.callback = .controls
        item.statusBar = .controls
        if setting == .mouseSpeed { item.slider = MenuSlider(minimum: 2, maximum: 30) }
        if setting == .joystickThreshold { item.slider = MenuSlider(minimum: 0.05, maximum: 0.75) }
        return item
    }

    /// Reads each variable the controls set, resets it to find its default, and sets it back
    /// (`Controls_InitCvars`).
    ///
    /// Only the menu's unreachable defaults button would read the defaults, so they aren't kept; the reset
    /// and the setting back are.
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    private func readControlVariables() throws(EngineError) {
        for name in Self.controlVariables {
            let value = services.variableValue(name)
            services.resetVariable(name)
            _ = services.variableValue(name)
            try services.setVariableValue(name, to: value)
        }
    }

    /// The place of a control in the menu.
    ///
    /// - Parameter identifier: The control's `id`.
    /// - Returns: Its place, or `nil` for an `id` that isn't a control.
    func controlIndex(_ identifier: Int32) -> Int? {
        Self.controlOrder.firstIndex(of: identifier).map { Self.firstControl + $0 }
    }

    /// Shows the current group's controls in a column centred on the screen, greys out all but the control at
    /// the cursor while a key is awaited, and marks the current group's tab (`Controls_Update`).
    mutating func updateControls() {
        guard var framework = menus[.controls] else { return }
        for identifier in Self.controlOrder {
            if let index = controlIndex(identifier) { framework.items[index].flags.formUnion([.hidden, .inactive]) }
        }
        let group = Self.controlGroups[controls.section]
        var y = (480 - Int32(group.count) * Self.smallHeight) / 2
        for identifier in group {
            guard let index = controlIndex(identifier) else { continue }
            framework.items[index].flags.subtract([.grayed, .hidden, .inactive])
            framework.items[index].x = 320
            framework.items[index].y = y
            framework.items[index].left = 320 - 19 * Self.smallWidth
            framework.items[index].right = 320 + 21 * Self.smallWidth
            framework.items[index].top = y
            framework.items[index].bottom = y + Self.smallHeight
            y += Self.smallHeight
        }
        if controls.isWaitingForKey {
            for index in framework.items.indices { framework.items[index].flags.insert(.grayed) }
            if framework.items.indices.contains(framework.cursor) {
                framework.items[framework.cursor].flags.remove(.grayed)
            }
            framework.items[Self.controlsName].flags.remove(.grayed)
            menus[.controls] = framework
            return
        }
        for index in framework.items.indices { framework.items[index].flags.remove(.grayed) }
        for tab in Self.controlTabs {
            framework.items[tab].flags.subtract([.grayed, .highlight, .highlightIfFocus])
            framework.items[tab].flags.insert(.pulseIfFocus)
        }
        let current = Self.controlTabs[controls.section]
        framework.items[current].flags.remove(.pulseIfFocus)
        framework.items[current].flags.formUnion([.highlight, .highlightIfFocus])
        menus[.controls] = framework
    }
}
