// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The server information menu's buttons, as their `id`s in `ui_serverinfo.c`.
///
/// ```swift
/// let button = ServerInformationMenuItem(rawValue: 100)  // .add
/// ```
enum ServerInformationMenuItem: Int32 {
    /// ADD TO FAVORITES (`ID_ADD`).
    case add = 100

    /// Back (`ID_BACK`).
    case back = 101
}

extension NativeUserInterface {
    /// The most favourite servers (`MAX_FAVORITESERVERS`).
    static let maximumFavourites = 16

    /// Opens the server's information, a key and its value to a line (`UI_ServerInfoMenu`, `ui_serverinfo.c`).
    ///
    /// ADD TO FAVORITES is grayed while this machine runs the server.
    ///
    /// ```swift
    /// try serverInformationMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func serverInformationMenu() throws(EngineError) {
        registerPictures(MenuArt.framesAndBack)
        menus[.serverInformation] = MenuFramework(draw: .serverInformation, wrapsAround: true, isFullscreen: true)
        var add = MenuItem(type: .proportionalText, x: 320, y: 371)
        add.flags = [.centreJustify, .pulseIfFocus]
        add.callback = .serverInformation
        add.identifier = ServerInformationMenuItem.add.rawValue
        add.text = MenuText(string: "ADD TO FAVORITES", style: [.centre, .smallFont], colour: Self.colourRed)
        if services.variableValue("sv_running") != 0 { add.flags.insert(.grayed) }
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: ServerInformationMenuItem.back.rawValue,
            callback: .serverInformation, onRight: false)
        let text = information(Self.serverInformationString)
        serverInformation = ServerInformationState(
            text: text, lineCount: Int32(min(Self.informationPairs(text).count, 16)))
        for item in titleAndFrames("SERVER INFO") + [add, back] { try addItem(item, to: .serverInformation) }
        try pushMenu(.serverInformation)
    }

    /// Returns an info string's keys and values as id reads them one pair at a time, up to the first empty key
    /// (`Info_NextPair`, `q_shared.c`).
    ///
    /// A key at the very end without a backslash after it is a pair with an empty value.
    ///
    /// ```swift
    /// NativeUserInterface.informationPairs("\\a\\1\\b")  // [("a", "1"), ("b", "")]
    /// ```
    ///
    /// - Parameter text: The info string.
    /// - Returns: The pairs, in order.
    static func informationPairs(_ text: String) -> [(key: String, value: String)] {
        let bytes = text.gameBytes
        let backslash = UInt8(ascii: "\\")
        var pairs: [(key: String, value: String)] = []
        var index = 0
        while true {
            if index < bytes.count, bytes[index] == backslash { index += 1 }
            let keyStart = index
            while index < bytes.count, bytes[index] != backslash { index += 1 }
            let key = String(gameBytes: Array(bytes[keyStart..<index]))
            if key.isEmpty { break }
            guard index < bytes.count else {
                pairs.append((key, ""))
                break
            }
            index += 1
            let valueStart = index
            while index < bytes.count, bytes[index] != backslash { index += 1 }
            pairs.append((key, String(gameBytes: Array(bytes[valueStart..<index]))))
        }
        return pairs
    }

    /// Draws each key right of the middle's left in red and its value to the right, then the items
    /// (`ServerInfo_MenuDraw`, `ui_serverinfo.c`).
    ///
    /// Every pair is drawn, even past the 16 that place the list.
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawServerInformation() throws(EngineError) {
        var y = Self.screenHeight / 2 - serverInformation.lineCount * Self.smallHeight / 2 - 20
        for (key, value) in Self.informationPairs(serverInformation.text) {
            drawString(x: 312, y: y, text: key + ":", style: [.right, .smallFont], colour: Self.colourRed)
            drawString(x: 328, y: y, text: value, style: .smallFont, colour: Self.textNormal)
            y += Self.smallHeight
        }
        try drawItems(of: .serverInformation)
    }

    /// Adds the server to the favourites and closes the menu on ADD TO FAVORITES, or closes it on Back
    /// (`ServerInfo_Event`, `ui_serverinfo.c`).
    ///
    /// - Parameters:
    ///   - identifier: The button's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when setting the variable or closing the menu fails.
    mutating func serverInformationEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let button = ServerInformationMenuItem(rawValue: identifier) else { return }
        if button == .add { try addFavourite() }
        try popMenu()
    }

    /// Puts the address of the server the client is on into the first favourite that is empty or does not start
    /// with a digit, unless a favourite already holds it (`Favorites_Add`, `ui_serverinfo.c`).
    ///
    /// The addresses are compared without regard to case, each cut to the 127 bytes of id's buffers.
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    private func addFavourite() throws(EngineError) {
        func address(_ name: String) -> String {
            String(gameBytes: Array(services.variableText(name).gameBytes.prefix(127)))
        }
        let current = address("cl_currentServerAddress")
        guard !current.isEmpty else { return }
        var best = 0
        for number in 1...Self.maximumFavourites {
            let favourite = address("server\(number)")
            if current.matchesIgnoringCase(favourite) { return }
            let first = favourite.gameBytes.first ?? 0
            if !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first), best == 0 { best = number }
        }
        if best != 0 { try services.setVariable("server\(best)", to: current) }
    }
}
