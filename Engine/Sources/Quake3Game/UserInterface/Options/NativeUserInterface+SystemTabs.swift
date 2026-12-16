// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The four pages of the system setup, as the tabs down their left side.
///
/// The display, sound and network pages number their tabs 10 to 13 (`ID_GRAPHICS` to `ID_NETWORK` in
/// `ui_display.c`, `ui_sound.c` and `ui_network.c`); the graphics page numbers them 106 to 109 (`ui_video.c`).
enum SystemTab: Int32, CaseIterable {
    /// The graphics options (`ID_GRAPHICS`).
    case graphics = 0

    /// The display options (`ID_DISPLAY`).
    case display = 1

    /// The sound options (`ID_SOUND`).
    case sound = 2

    /// The network options (`ID_NETWORK`).
    case network = 3

    /// The tab's text.
    var title: String {
        switch self {
        case .graphics: "GRAPHICS"
        case .display: "DISPLAY"
        case .sound: "SOUND"
        case .network: "NETWORK"
        }
    }
}

extension NativeUserInterface {
    /// Returns the four system tabs: red proportional text right-aligned at 216, from 54 above the middle of the
    /// screen down; the page's own tab doesn't pulse.
    ///
    /// - Parameters:
    ///   - current: The page they are on.
    ///   - firstIdentifier: The graphics tab's `id`; the others follow it.
    ///   - callback: The page's callback.
    /// - Returns: The tabs, graphics first.
    func systemTabs(current: SystemTab, firstIdentifier: Int32, callback: MenuCallback) -> [MenuItem] {
        SystemTab.allCases.map { tab in
            var item = MenuItem(
                type: .proportionalText, x: 216, y: 240 + (tab.rawValue - 2) * NativeClientGame.proportionalHeight)
            item.flags = tab == current ? [.rightJustify] : [.rightJustify, .pulseIfFocus]
            item.identifier = firstIdentifier + tab.rawValue
            item.callback = callback
            item.text = MenuText(string: tab.title, style: .right, colour: Self.colourRed)
            return item
        }
    }

    /// Leaves one system page for another through its tab, as each page's event function does.
    ///
    /// - Parameters:
    ///   - tab: The tab chosen.
    ///   - current: The page it was chosen on, which stays open.
    /// - Throws: `EngineError` when a menu can't be closed or opened.
    mutating func openSystemTab(_ tab: SystemTab, from current: SystemTab) throws(EngineError) {
        guard tab != current else { return }
        try popMenu()
        switch tab {
        case .graphics: try graphicsOptionsMenu()
        case .display: try displayOptionsMenu()
        case .sound: try soundOptionsMenu()
        case .network: try networkOptionsMenu()
        }
    }

    /// Opens a system page with the cursor on its own tab, as `UI_DisplayOptionsMenu` and its siblings do.
    ///
    /// - Parameters:
    ///   - menu: The page.
    ///   - tab: Its tab, whose place is 3 more than its number.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func pushSystemPage(_ menu: MenuIdentifier, tab: SystemTab) throws(EngineError) {
        try pushMenu(menu)
        try setCursor(of: menu, to: 3 + Int(tab.rawValue))
    }
}
