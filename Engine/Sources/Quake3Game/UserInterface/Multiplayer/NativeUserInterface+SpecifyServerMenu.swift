// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The specify-server menu's buttons, as their `id`s in `ui_specifyserver.c`.
///
/// ```swift
/// let button = SpecifyServerMenuItem(rawValue: 103)  // .go
/// ```
enum SpecifyServerMenuItem: Int32 {
    /// Back (`ID_SPECIFYSERVERBACK`).
    case back = 102

    /// Fight, which connects (`ID_SPECIFYSERVERGO`).
    case go = 103
}

extension NativeUserInterface {
    /// The place of the address field among the specify-server menu's items, after the banner and frames.
    static let specifyServerAddressIndex = 3

    /// Opens the menu that connects to an address typed in, its port 27960 to start with
    /// (`UI_SpecifyServerMenu` and `SpecifyServer_MenuInit`, `ui_specifyserver.c`).
    ///
    /// ```swift
    /// try specifyServerMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func specifyServerMenu() throws(EngineError) {
        registerPictures(MenuArt.specifyServer)
        menus[.specifyServer] = MenuFramework(wrapsAround: true, isFullscreen: true)
        var address = MenuItem(type: .field, name: "Address:", x: 206, y: 220)
        address.flags = [.pulseIfFocus, .smallFont]
        address.field.widthInCharacters = 38
        address.field.maximumCharacters = 80
        var port = MenuItem(type: .field, name: "Port:", x: 206, y: 250)
        port.flags = [.pulseIfFocus, .smallFont, .numbersOnly]
        port.field.widthInCharacters = 6
        port.field.maximumCharacters = 5
        let go = button(
            "menu/art/fight_0", focus: "menu/art/fight_1", identifier: SpecifyServerMenuItem.go.rawValue,
            callback: .specifyServer, onRight: true)
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: SpecifyServerMenuItem.back.rawValue,
            callback: .specifyServer, onRight: false)
        for item in titleAndFrames("SPECIFY SERVER") + [address, port, go, back] {
            try addItem(item, to: .specifyServer)
        }
        menus[.specifyServer]?.items[Self.specifyServerAddressIndex + 1].field.text = "27960"
        try pushMenu(.specifyServer)
    }

    /// Connects to the address and port typed in, or closes the menu (`SpecifyServer_Event`,
    /// `ui_specifyserver.c`).
    ///
    /// Nothing happens without an address; without a port the address goes alone.
    ///
    /// - Parameters:
    ///   - identifier: The button's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menu fails.
    mutating func specifyServerEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch SpecifyServerMenuItem(rawValue: identifier) {
        case .go:
            let items = menus[.specifyServer]?.items ?? []
            guard items.count > Self.specifyServerAddressIndex + 1 else { return }
            let address = items[Self.specifyServerAddressIndex].field.text
            let port = items[Self.specifyServerAddressIndex + 1].field.text
            guard !address.isEmpty else { return }
            try services.executeText("connect \(address)\(port.isEmpty ? "" : ":" + port)\n", timing: .append)
        case .back: try popMenu()
        case nil: break
        }
    }
}
