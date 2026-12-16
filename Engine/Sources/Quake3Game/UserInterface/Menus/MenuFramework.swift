// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A menu: its items, the item with the cursor and how it is drawn (`menuframework_s`, `ui_local.h`).
///
/// id keeps each menu in a static structure of its file and stacks pointers to them; here
/// ``NativeUserInterface`` keeps each in its ``NativeUserInterface/menus`` under a ``MenuIdentifier`` and stacks
/// the identifiers. A menu's file builds it afresh each time it opens, adding its items with
/// ``NativeUserInterface/addItem(_:to:)``, then pushes it (``NativeUserInterface/pushMenu(_:)``).
///
/// ```swift
/// menus[.main] = MenuFramework(isFullscreen: true, showsLogo: true)
/// try addItem(item, to: .main)
/// try pushMenu(.main)
/// ```
struct MenuFramework {
    /// The item with the cursor, or a number outside ``items`` for none (`cursor`).
    var cursor = 0

    /// The item that had the cursor before it last moved, or -1 (`cursor_prev`).
    var previousCursor = 0

    /// The items, in the order they were added (`items` and `nitems`).
    var items: [MenuItem] = []

    /// What draws the menu in place of the framework's drawing, or `nil` (`draw`).
    var draw: MenuDraw?

    /// What takes the menu's keys in place of the framework's handling, or `nil` (`key`).
    var key: MenuKey?

    /// A Boolean value that indicates whether the cursor goes round from the last item to the first
    /// (`wrapAround`).
    var wrapsAround = false

    /// A Boolean value that indicates whether the menu covers the whole screen, over a background
    /// (`fullscreen`).
    var isFullscreen = false

    /// A Boolean value that indicates whether a full-screen menu's background has the logo (`showlogo`).
    var showsLogo = false

    /// The most items a menu holds (`MAX_MENUITEMS`).
    static let maximumItems = 64
}
