// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The menu framework: adding items, moving the cursor and running callbacks (`ui_qmenu.c`).
extension NativeUserInterface {
    /// Returns an item of a menu, or `nil` when the menu or the index doesn't exist.
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place in the menu.
    /// - Returns: A copy of the item.
    func item(_ menu: MenuIdentifier, _ index: Int) -> MenuItem? {
        guard let items = menus[menu]?.items, items.indices.contains(index) else { return nil }
        return items[index]
    }

    /// Replaces an item of a menu, if it exists.
    ///
    /// - Parameters:
    ///   - item: The item's new state.
    ///   - menu: The menu.
    ///   - index: The item's place in the menu.
    mutating func store(_ item: MenuItem, in menu: MenuIdentifier, at index: Int) {
        guard menus[menu]?.items.indices.contains(index) == true else { return }
        menus[menu]?.items[index] = item
    }

    /// Returns the place of the item with the cursor, or `nil` when the cursor is on no item
    /// (`Menu_ItemAtCursor`).
    ///
    /// - Parameter menu: The menu.
    /// - Returns: The item's place.
    func itemAtCursor(of menu: MenuIdentifier) -> Int? {
        guard let framework = menus[menu], framework.items.indices.contains(framework.cursor) else { return nil }
        return framework.cursor
    }

    /// Adds an item to a menu, measuring it as its type asks unless it says not to (`Menu_AddItem`).
    ///
    /// ```swift
    /// try addItem(MenuItem(type: .proportionalText, x: 320, y: 168), to: .main)
    /// ```
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - menu: The menu, made empty if it doesn't exist.
    /// - Throws: `EngineError.drop(_:)` when the menu holds 64 items already.
    mutating func addItem(_ item: MenuItem, to menu: MenuIdentifier) throws(EngineError) {
        guard menus[menu, default: MenuFramework()].items.count < MenuFramework.maximumItems else {
            throw error("Menu_AddItem: excessive items")
        }
        var item = item
        item.position = menus[menu, default: MenuFramework()].items.count
        item.flags.remove(.hasMouseFocus)
        if !item.flags.contains(.noDefaultInitialisation) {
            initialiseItem(&item)
        }
        menus[menu, default: MenuFramework()].items.append(item)
    }

    /// Tells the item that lost the cursor and the one that gained it, if the cursor moved (`Menu_CursorMoved`).
    ///
    /// - Parameter menu: The menu.
    /// - Throws: `EngineError` when a callback stops the level.
    mutating func cursorMoved(in menu: MenuIdentifier) throws(EngineError) {
        guard let framework = menus[menu], framework.previousCursor != framework.cursor else { return }
        if let previous = item(menu, framework.previousCursor), let callback = previous.callback {
            try runCallback(callback, menu: menu, item: framework.previousCursor, event: .lostFocus)
        }
        let cursor = menus[menu]?.cursor ?? -1
        if let current = item(menu, cursor), let callback = current.callback {
            try runCallback(callback, menu: menu, item: cursor, event: .gotFocus)
        }
    }

    /// Moves the cursor to an item unless it is grey or inactive (`Menu_SetCursor`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    /// - Throws: `EngineError` when a callback stops the level.
    mutating func setCursor(of menu: MenuIdentifier, to index: Int) throws(EngineError) {
        guard let target = item(menu, index), target.flags.isDisjoint(with: [.grayed, .inactive]) else { return }
        let previous = menus[menu]?.cursor ?? 0
        menus[menu]?.previousCursor = previous
        menus[menu]?.cursor = index
        try cursorMoved(in: menu)
    }

    /// Moves the cursor on from where it is in direction `direction` to the first item it can stop on,
    /// going round if the menu wraps, or back to where it was (`Menu_AdjustCursor`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - direction: 1 to go down the items, -1 to go up.
    mutating func adjustCursor(of menu: MenuIdentifier, direction: Int) {
        guard var framework = menus[menu] else { return }
        var hasWrapped = false
        while true {
            while framework.items.indices.contains(framework.cursor),
                !framework.items[framework.cursor].flags.isDisjoint(with: [.grayed, .mouseOnly, .inactive])
            {
                framework.cursor += direction
            }
            let isPast = direction == 1 ? framework.cursor >= framework.items.count : framework.cursor < 0
            guard isPast else { break }
            if framework.wrapsAround {
                if hasWrapped {
                    framework.cursor = framework.previousCursor
                    break
                }
                framework.cursor = direction == 1 ? 0 : framework.items.count - 1
                hasWrapped = true
                continue
            }
            framework.cursor = framework.previousCursor
            break
        }
        menus[menu] = framework
    }

    /// Runs an item's callback because it was chosen, and returns the sound to play (`Menu_ActivateItem`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    /// - Returns: The move sound, or 0 when the item has no callback or is silent.
    /// - Throws: `EngineError` when the callback stops the level.
    mutating func activateItem(in menu: MenuIdentifier, at index: Int) throws(EngineError) -> Int32 {
        guard let target = item(menu, index), let callback = target.callback else { return 0 }
        try runCallback(callback, menu: menu, item: index, event: .activated)
        return target.flags.contains(.silent) ? 0 : media.moveSound
    }

    /// Takes a key for a menu: escape closes it, the item with the cursor takes the key if it can, and the
    /// arrows, tab and enter move the cursor and choose items (`Menu_DefaultKey`).
    ///
    /// F11 and F12 are the debug build's: F11 shows the items' bounds and the cursor's place, F12 queues a
    /// screenshot.
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - key: The key's number.
    /// - Returns: The sound to play, 0 for none.
    /// - Throws: `EngineError` when closing the menu or a callback fails.
    mutating func defaultKey(_ menu: MenuIdentifier, key: Int32) throws(EngineError) -> Int32 {
        if key == KeyNumber.mouse2 || key == KeyNumber.escape {
            try popMenu()
            return media.outSound
        }
        guard let framework = menus[menu], !framework.items.isEmpty else { return 0 }
        var key = key
        let cursorItem = itemAtCursor(of: menu)
        if let index = cursorItem, let target = item(menu, index), target.flags.isDisjoint(with: [.grayed, .inactive]) {
            let sound = try widgetKey(menu: menu, index: index, key: &key)
            if sound != 0 { return sound }
        }
        let isAuxiliary = KeyNumber.firstJoystickButtons.contains(key) || KeyNumber.auxiliaryButtons.contains(key)
        switch key {
        case KeyNumber.f11:
            isDebugging.toggle()
        case KeyNumber.f12:
            try services.executeText("screenshot\n", timing: .append)
        case KeyNumber.keypadUpArrow, KeyNumber.upArrow:
            return try stepCursor(of: menu, direction: -1)
        case KeyNumber.tab, KeyNumber.keypadDownArrow, KeyNumber.downArrow:
            return try stepCursor(of: menu, direction: 1)
        case KeyNumber.mouse1, KeyNumber.mouse3:
            if let index = cursorItem, let target = item(menu, index), target.flags.contains(.hasMouseFocus),
                target.flags.isDisjoint(with: [.grayed, .inactive])
            {
                return try activateItem(in: menu, at: index)
            }
        case KeyNumber.keypadEnter, KeyNumber.enter:
            return try chooseItem(at: cursorItem, of: menu)
        default:
            if isAuxiliary { return try chooseItem(at: cursorItem, of: menu) }
        }
        return 0
    }

    /// Chooses the item with the cursor from the keyboard, unless only the mouse may choose it.
    ///
    /// - Parameters:
    ///   - index: The item with the cursor, or `nil`.
    ///   - menu: The menu.
    /// - Returns: The sound to play, 0 for none.
    /// - Throws: `EngineError` when the callback stops the level.
    private mutating func chooseItem(at index: Int?, of menu: MenuIdentifier) throws(EngineError) -> Int32 {
        guard let index, let target = item(menu, index),
            target.flags.isDisjoint(with: [.mouseOnly, .grayed, .inactive])
        else { return 0 }
        return try activateItem(in: menu, at: index)
    }

    /// Moves the cursor one item up or down and tells the items, returning the move sound if it moved.
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - direction: 1 for down, -1 for up.
    /// - Returns: The move sound, or 0 when the cursor stayed.
    /// - Throws: `EngineError` when a callback stops the level.
    private mutating func stepCursor(of menu: MenuIdentifier, direction: Int) throws(EngineError) -> Int32 {
        let previous = menus[menu]?.cursor ?? 0
        menus[menu]?.previousCursor = previous
        menus[menu]?.cursor = previous + direction
        adjustCursor(of: menu, direction: direction)
        guard menus[menu]?.cursor != previous else { return 0 }
        try cursorMoved(in: menu)
        return media.moveSound
    }

    /// Takes a key while the module catches keys, playing the sound the menu returns (`UI_KeyEvent`,
    /// `ui_atoms.c`).
    ///
    /// - Parameters:
    ///   - key: The key's number.
    ///   - isDown: Whether it went down; keys going up are ignored.
    /// - Throws: `EngineError` when the menu's work stops the level.
    mutating func handleKey(_ key: Int32, isDown: Bool) throws(EngineError) {
        guard let menu = activeMenu, isDown else { return }
        var sound: Int32 = 0
        if let handler = menus[menu]?.key {
            try menuKey(handler, menu, key: key, sound: &sound)
        } else {
            sound = try defaultKey(menu, key: key)
        }
        if sound > 0, sound != media.nullSound {
            try services.startLocalSound(sound, channel: Self.localSoundChannel)
        }
    }

    /// Moves the mouse cursor, kept on the screen, and gives the menu's cursor to the item under it
    /// (`UI_MouseEvent`, `ui_atoms.c`).
    ///
    /// - Parameters:
    ///   - x: The movement across, in the layout.
    ///   - y: The movement down.
    /// - Throws: `EngineError` when a callback stops the level.
    mutating func moveCursor(x: Int32, y: Int32) throws(EngineError) {
        guard let menu = activeMenu else { return }
        cursorX = min(max(cursorX + x, 0), Self.screenWidth)
        cursorY = min(max(cursorY + y, 0), Self.screenHeight)
        let items = menus[menu]?.items ?? []
        for (index, target) in items.enumerated() {
            if !target.flags.isDisjoint(with: [.grayed, .inactive]) { continue }
            if cursorX < target.left || cursorX > target.right || cursorY < target.top || cursorY > target.bottom {
                continue
            }
            if menus[menu]?.cursor != index {
                try setCursor(of: menu, to: index)
                let previous = menus[menu]?.previousCursor ?? -1
                // id clears the flag through the previous cursor even when it is -1; this skips that.
                if var item = item(menu, previous) {
                    item.flags.remove(.hasMouseFocus)
                    store(item, in: menu, at: previous)
                }
                if let cursor = menus[menu]?.cursor, let current = item(menu, cursor), !current.flags.contains(.silent)
                {
                    try services.startLocalSound(media.moveSound, channel: Self.localSoundChannel)
                }
            }
            if let cursor = menus[menu]?.cursor, var current = item(menu, cursor) {
                current.flags.insert(.hasMouseFocus)
                store(current, in: menu, at: cursor)
            }
            return
        }
        if !items.isEmpty, let cursor = menus[menu]?.cursor, var current = item(menu, cursor) {
            current.flags.remove(.hasMouseFocus)
            store(current, in: menu, at: cursor)
        }
    }
}
