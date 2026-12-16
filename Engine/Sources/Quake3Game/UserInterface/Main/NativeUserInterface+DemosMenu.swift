// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The demos menu's items, as their `id`s in `ui_demo2.c`.
///
/// ```swift
/// let item = DemosMenuItem(rawValue: 11)  // .go
/// ```
enum DemosMenuItem: Int32 {
    /// Back (`ID_BACK`).
    case back = 10

    /// Play, which plays the chosen demo (`ID_GO`).
    case go = 11

    /// The list of demos (`ID_LIST`).
    case list = 12

    /// The arrow that moves the choice a column right (`ID_RIGHT`).
    case right = 13

    /// The arrow that moves the choice a column left (`ID_LEFT`).
    case left = 14
}

extension NativeUserInterface {
    /// The most demos the menu lists (`MAX_DEMOS`).
    static let maximumDemos = 128

    /// The place of the list among the demos menu's items, after the banner and the frames.
    static let demosListIndex = 3

    /// Opens the demos recorded with this protocol, in three columns (`UI_DemosMenu` and `Demos_MenuInit`,
    /// `ui_demo2.c`).
    ///
    /// The names are listed in capitals; only an old `.dm3` extension is taken off. With no demos the list holds
    /// one line saying so and Play is hidden.
    ///
    /// ```swift
    /// try demosMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func demosMenu() throws(EngineError) {
        menus[.demos] = MenuFramework(wrapsAround: true, isFullscreen: true)
        registerPictures(MenuArt.demos)
        var arrows = MenuItem(type: .bitmap, name: "menu/art/arrows_horz_0", x: 320 - 64, y: 400)
        arrows.flags = .inactive
        arrows.bitmap.width = 128
        arrows.bitmap.height = 48
        var sides: [MenuItem] = []
        for (identifier, focus, x) in [
            (DemosMenuItem.left, "menu/art/arrows_horz_left", Int32(320 - 64)),
            (DemosMenuItem.right, "menu/art/arrows_horz_right", Int32(320)),
        ] {
            var side = MenuItem(type: .bitmap, x: x, y: 400)
            side.flags = [.leftJustify, .pulseIfFocus, .mouseOnly]
            side.identifier = identifier.rawValue
            side.callback = .demos
            side.bitmap.width = 64
            side.bitmap.height = 48
            side.bitmap.focusPicture = focus
            sides.append(side)
        }
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: DemosMenuItem.back.rawValue, callback: .demos,
            onRight: false)
        var go = button(
            "menu/art/play_0", focus: "menu/art/play_1", identifier: DemosMenuItem.go.rawValue, callback: .demos,
            onRight: true)
        var list = MenuItem(type: .scrollList, x: 118, y: 130)
        list.flags = .pulseIfFocus
        list.callback = .demos
        list.identifier = DemosMenuItem.list.rawValue
        list.list.width = 16
        list.list.height = 14
        list.list.columns = 3
        let protocolNumber = Int32(truncating: services.variableValue("protocol"))
        var names = services.listFiles(in: "demos", extension: "dm_\(protocolNumber)", capacity: 128 * 16)
        if names.isEmpty {
            names = ["No Demos Found."]
            go.flags.formUnion([.inactive, .hidden])
        }
        list.list.names = names.prefix(Self.maximumDemos).map { name in
            var bytes = name.gameBytes
            if bytes.count >= 4, String(gameBytes: Array(bytes.suffix(4))).matchesIgnoringCase(".dm3") {
                bytes.removeLast(4)
            }
            return String(gameBytes: bytes.map(\.uppercasedASCII))
        }
        list.list.count = Int32(list.list.names.count)
        for item in titleAndFrames("DEMOS") + [list, arrows] + sides + [back, go] { try addItem(item, to: .demos) }
        try pushMenu(.demos)
    }

    /// Plays the chosen demo, closes the menu, or moves the choice a column (`Demos_MenuEvent`, `ui_demo2.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menu fails.
    mutating func demosMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, var list = item(.demos, Self.demosListIndex) else { return }
        switch DemosMenuItem(rawValue: identifier) {
        case .go:
            try forceMenuOff()
            let names = list.list.names
            let name = names.indices.contains(Int(list.value)) ? names[Int(list.value)] : ""
            try services.executeText("demo \(name)\n", timing: .append)
        case .back: try popMenu()
        case .left, .right:
            let key = identifier == DemosMenuItem.left.rawValue ? KeyNumber.leftArrow : KeyNumber.rightArrow
            let result = scrollListKey(&list, key: key)
            store(list, in: .demos, at: Self.demosListIndex)
            if result.tellsCallback { try demosMenuEvent(DemosMenuItem.list.rawValue, event: .gotFocus) }
        case .list, nil: break
        }
    }
}
