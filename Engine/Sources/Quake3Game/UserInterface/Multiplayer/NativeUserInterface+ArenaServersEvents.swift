// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Runs a refresh's next step while one is going, then draws the items (`ArenaServers_MenuDraw`,
    /// `ui_servers2.c`).
    ///
    /// - Throws: `EngineError` when a ping command or an item's drawing fails.
    mutating func drawArenaServersMenu() throws(EngineError) {
        if arenaServers.isRefreshing { try refreshServers() }
        try drawItems(of: .arenaServers)
    }

    /// Stops a refresh on the space bar, removes the chosen favourite on Delete, and keeps the favourites
    /// before Escape or the right button leave (`ArenaServers_MenuKey`, `ui_servers2.c`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when a variable can't be set or the menu closed.
    mutating func arenaServersKey(_ key: Int32) throws(EngineError) -> Int32 {
        if key == KeyNumber.space, arenaServers.isRefreshing {
            stopServerRefresh()
            return media.moveSound
        }
        if key == KeyNumber.delete || key == KeyNumber.keypadDelete, serverLists.source == .favourites,
            itemAtCursor(of: .arenaServers) == ArenaServersPlace.list.rawValue
        {
            removeServer()
            updateServerMenu()
            return media.moveSound
        }
        if key == KeyNumber.mouse2 || key == KeyNumber.escape {
            stopServerRefresh()
            try saveFavourites()
        }
        return try defaultKey(.arenaServers, key: key)
    }

    /// Does what a browser control asks: changes the source, a filter or the sort, scrolls, refreshes, opens
    /// another menu, connects, removes a favourite or asks about PunkBuster (`ArenaServers_Event`,
    /// `ui_servers2.c`).
    ///
    /// Only the list acts on an event other than choosing: getting the cursor shows its server's level shot.
    ///
    /// - Parameters:
    ///   - identifier: The control's `id`.
    ///   - event: What happened to it.
    /// - Throws: `EngineError` when a variable, a command or a menu fails.
    mutating func arenaServersEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard let control = ArenaServersMenuItem(rawValue: identifier), event == .activated || control == .list
        else { return }
        func value(_ place: ArenaServersPlace) -> Int32 { menus[.arenaServers]?.items[place.rawValue].value ?? 0 }
        switch control {
        case .master:
            let source = value(.master) >= 1 ? value(.master) + 1 : value(.master)
            try services.setVariableValue("ui_browserMaster", to: Float(source))
            try setServerSource(source)
        case .gameType:
            try services.setVariableValue("ui_browserGameType", to: Float(value(.gameType)))
            serverLists.gameType = value(.gameType)
            updateServerMenu()
        case .sortKey:
            try services.setVariableValue("ui_browserSortKey", to: Float(value(.sortKey)))
            if serverLists.sortKey != value(.sortKey) {
                serverLists.sortKey = value(.sortKey)
                sortServers()
            }
            updateServerMenu()
        case .showFull:
            try services.setVariableValue("ui_browserShowFull", to: Float(value(.showFull)))
            serverLists.showsFull = value(.showFull)
            updateServerMenu()
        case .showEmpty:
            try services.setVariableValue("ui_browserShowEmpty", to: Float(value(.showEmpty)))
            serverLists.showsEmpty = value(.showEmpty)
            updateServerMenu()
        case .list:
            guard event == .gotFocus, var items = menus[.arenaServers]?.items else { return }
            updateServerPicture(&items)
            menus[.arenaServers]?.items = items
        case .scrollUp, .scrollDown:
            guard var list = item(.arenaServers, ArenaServersPlace.list.rawValue) else { return }
            let result = scrollListKey(&list, key: control == .scrollUp ? KeyNumber.upArrow : KeyNumber.downArrow)
            store(list, in: .arenaServers, at: ArenaServersPlace.list.rawValue)
            if result.tellsCallback { try arenaServersEvent(ArenaServersMenuItem.list.rawValue, event: .gotFocus) }
        default: try arenaServersButton(control)
        }
    }

    /// Does what one of the browser's buttons or the PunkBuster spin control asks (the rest of
    /// `ArenaServers_Event`, `ui_servers2.c`).
    ///
    /// - Parameter control: The control.
    /// - Throws: `EngineError` when a variable, a command or a menu fails.
    private mutating func arenaServersButton(_ control: ArenaServersMenuItem) throws(EngineError) {
        switch control {
        case .back:
            stopServerRefresh()
            try saveFavourites()
            try popMenu()
        case .refresh: try startServerRefresh()
        case .specify: try specifyServerMenu()
        case .create: try startServerMenu(isMultiplayer: true)
        case .connect:
            let line = menus[.arenaServers]?.items[ArenaServersPlace.list.rawValue].value ?? 0
            if let reference = arenaServers.table[Int(line)] {
                try services.executeText("connect \(server(reference).address)\n", timing: .append)
            }
        case .remove:
            removeServer()
            updateServerMenu()
        case .punkBuster:
            let isEnabling = menus[.arenaServers]?.items[ArenaServersPlace.punkBuster.rawValue].value != 0
            try confirmMenu(
                isEnabling ? "Enable Punkbuster?" : "Disable Punkbuster?", style: [.centre, .inverse, .smallFont],
                drawing: nil, action: isEnabling ? .enablePunkBuster : .disablePunkBuster)
        default: break
        }
    }

    /// Sets PunkBuster's state after a yes, shows what disabling means, and sets the browser's spin control
    /// back to `cl_punkbuster` (`Punkbuster_ConfirmEnable` and `Punkbuster_ConfirmDisable`, `ui_servers2.c`).
    ///
    /// - Parameters:
    ///   - isEnabling: Whether the question was to enable it.
    ///   - result: Whether the answer was yes.
    /// - Throws: `EngineError` when the message can't be opened.
    mutating func confirmPunkBuster(isEnabling: Bool, result: Bool) throws(EngineError) {
        if result {
            services.setPunkBusterStatus(isEnabling ? 1 : 0)
            if !isEnabling {
                try message(["PunkBuster will be", "disabled the next time", "Quake III Arena", "is started."])
            }
        }
        let value = Int32(truncating: min(max(services.variableValue("cl_punkbuster"), 0), 1))
        menus[.arenaServers]?.items[ArenaServersPlace.punkBuster.rawValue].value = value
    }
}
