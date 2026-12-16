// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The places of the server browser's items, in the order `ArenaServers_MenuInit` adds them (`ui_servers2.c`).
///
/// ```swift
/// let list = items[ArenaServersPlace.list.rawValue]
/// ```
enum ArenaServersPlace: Int, CaseIterable {
    /// The banner, ARENA SERVERS.
    case banner

    /// The source spin control: local, internet or favourites.
    case master

    /// The game type spin control.
    case gameType

    /// The sort spin control.
    case sortKey

    /// The radio button that shows full servers.
    case showFull

    /// The radio button that shows empty servers.
    case showEmpty

    /// The chosen server's level shot.
    case picture

    /// The list of servers.
    case list

    /// The line that counts the servers.
    case status

    /// The line below it, with a hint.
    case statusBar

    /// The arrows' frame.
    case arrows

    /// The up arrow.
    case up

    /// The down arrow.
    case down

    /// The button that removes a favourite.
    case remove

    /// Back.
    case back

    /// The button that opens the specify-server menu.
    case specify

    /// The button that pings the servers again.
    case refresh

    /// The button that opens the start-server menu.
    case create

    /// The button that connects to the chosen server.
    case go

    /// The PunkBuster spin control.
    case punkBuster

    /// The PunkBuster logo.
    case punkBusterLogo
}

extension NativeUserInterface {
    /// The most servers a list holds (`MAX_LOCALSERVERS`, `MAX_GLOBALSERVERS` and `MAX_LISTBOXITEMS`).
    static let maximumListedServers = 128

    /// The most pings out at once (`MAX_PINGREQUESTS`).
    static let maximumPings = 32

    /// The size of an address's buffer (`MAX_ADDRESSLENGTH`).
    static let addressCapacity = 64

    /// The game type names, by the number a server gives, the last for any past 11 (`gamenames`).
    static let gameNames = [
        "DM ", "1v1", "SP ", "Team DM", "CTF", "One Flag CTF", "OverLoad", "Harvester", "Rocket Arena 3", "Q3F",
        "Urban Terror", "OSP", "???",
    ]

    /// The networks' names, by the number a server gives (`netnames`).
    static let networkNames = ["???", "UDP", "IPX"]

    /// The hint shown below the internet's servers (`quake3worldMessage`).
    static let quake3WorldMessage = "Visit www.quake3world.com - News, Community, Events, Files"

    /// The browser's items that are grayed while it pings (the flags `ArenaServers_UpdateMenu` changes).
    static let browserControls: [ArenaServersPlace] = [
        .master, .gameType, .sortKey, .showEmpty, .showFull, .list, .refresh, .go, .punkBuster,
    ]

    /// Returns the longest a ping may take before a server counts as not answering: `cl_maxPing`, at least 100
    /// (`ArenaServers_MaxPing`, `ui_servers2.c`).
    ///
    /// - Returns: The time in milliseconds.
    func maximumPing() -> Int32 {
        max(Int32(truncating: services.variableValue("cl_maxPing")), 100)
    }

    /// Returns how two servers compare under the browser's sort key (`ArenaServers_Compare`, `ui_servers2.c`).
    ///
    /// Names and maps compare without regard to case; open places sort most first, game types and pings
    /// least first, and equal pings by name.
    ///
    /// - Parameters:
    ///   - first: One server.
    ///   - second: The other.
    ///   - key: The sort key, 0 to 4.
    /// - Returns: A negative number when `first` goes first, a positive one when `second` does, otherwise 0.
    static func compareServers(_ first: ServerNode, _ second: ServerNode, key: Int32) -> Int {
        func names(_ a: String, _ b: String) -> Int { a.compareIgnoringCase(b).rawValue }
        func order(_ a: Int32, _ b: Int32) -> Int { a < b ? -1 : a == b ? 0 : 1 }
        switch key {
        case 0: return names(first.hostName, second.hostName)
        case 1: return names(first.mapName, second.mapName)
        case 2:
            let open = (
                max(first.maximumClients - first.clientCount, 0), max(second.maximumClients - second.clientCount, 0)
            )
            return -order(open.0, open.1)
        case 3: return order(first.gameType, second.gameType)
        case 4:
            let pings = order(first.pingTime, second.pingTime)
            return pings != 0 ? pings : names(first.hostName, second.hostName)
        default: return 0
        }
    }

    /// Sorts the shown source's servers by the sort key, as the bytecode's `qsort` orders them.
    mutating func sortServers() {
        var list = serverLists.current
        let key = serverLists.sortKey
        QVMLibrary.sort(&list, count: list.count) { Self.compareServers($0, $1, key: key) }
        serverLists.current = list
    }

    /// Returns the server a line of the list refers to, or an empty one for a place past its list's end.
    ///
    /// - Parameter reference: The list and the place.
    /// - Returns: The server.
    func server(_ reference: ServerReference) -> ServerNode {
        let list = serverLists.lists[Int(reference.source.rawValue)]
        return list.indices.contains(reference.index) ? list[reference.index] : ServerNode()
    }

    /// Points the level shot at the chosen server's map, or at nothing when the list is empty
    /// (`ArenaServers_UpdatePicture`, `ui_servers2.c`).
    ///
    /// - Parameter items: The browser's items.
    func updateServerPicture(_ items: inout [MenuItem]) {
        let list = items[ArenaServersPlace.list.rawValue]
        var picture = items[ArenaServersPlace.picture.rawValue]
        if list.list.count == 0 {
            picture.name = nil
        } else if let reference = arenaServers.table[Int(list.value)] {
            picture.name = formatted(capacity: 64, "levelshots/%s.tga", .string(server(reference).mapName))
        }
        picture.bitmap.shader = 0
        items[ArenaServersPlace.picture.rawValue] = picture
    }

    /// Updates the status lines, the grayed controls and the list's lines from the servers found so far
    /// (`ArenaServers_UpdateMenu`, `ui_servers2.c`).
    ///
    /// While pings are out the servers are sorted again each time. The lines leave out empty servers, full
    /// servers and other game types as the filters say; each line's server is recorded before the filters
    /// run, as id records it, so a list that filters out everything still refers to the last server.
    mutating func updateServerMenu() {
        guard var items = menus[.arenaServers]?.items, items.count == ArenaServersPlace.allCases.count else { return }
        let state = arenaServers
        let isMaster = serverLists.source == .global || serverLists.source == .mplayer
        let statusBar = ArenaServersPlace.statusBar.rawValue
        if state.queriedCount > 0 {
            if state.isRefreshing, state.currentPing <= state.queriedCount {
                items[ArenaServersPlace.status.rawValue].text.string = formatted(
                    capacity: 64, "%d of %d Arena Servers.", .integer(state.currentPing),
                    .integer(state.queriedCount))
                items[statusBar].text.string = "Press SPACE to stop"
                sortServers()
            } else {
                for place in Self.browserControls { items[place.rawValue].flags.remove(.grayed) }
                items[statusBar].text.string = isMaster ? Self.quake3WorldMessage : ""
            }
        } else {
            if state.isRefreshing {
                items[ArenaServersPlace.status.rawValue].text.string = "Scanning For Servers."
                items[statusBar].text.string = "Press SPACE to stop"
                for place in Self.browserControls { items[place.rawValue].flags.insert(.grayed) }
            } else {
                items[ArenaServersPlace.status.rawValue].text.string =
                    state.queriedCount < 0 ? "No Response From Master Server." : "No Servers Found."
                items[statusBar].text.string = isMaster ? Self.quake3WorldMessage : ""
                for place in Self.browserControls { items[place.rawValue].flags.remove(.grayed) }
                items[ArenaServersPlace.list.rawValue].flags.insert(.grayed)
                items[ArenaServersPlace.go.rawValue].flags.insert(.grayed)
            }
            setListLines(&items, count: 0)
            return
        }
        var count = 0
        for (index, node) in serverLists.current.enumerated() {
            arenaServers.table[count] = ServerReference(source: serverLists.source, index: index)
            guard isShown(node) else { continue }
            arenaServers.lines[count] = serverLine(node)
            count += 1
        }
        setListLines(&items, count: count)
    }

    /// Returns `true` if the filters let a server through; otherwise, `false`.
    ///
    /// - Parameter node: The server.
    /// - Returns: Whether its line is shown.
    private func isShown(_ node: ServerNode) -> Bool {
        if serverLists.showsEmpty == 0, node.clientCount == 0 { return false }
        if serverLists.showsFull == 0, node.clientCount == node.maximumClients { return false }
        let wanted: [Int32: GameType] = [1: .freeForAll, 2: .team, 3: .tournament, 4: .captureTheFlag]
        if let type = wanted[serverLists.gameType], node.gameType != type.rawValue { return false }
        return true
    }

    /// Returns a server's line: name, map, players, game, network, a coloured ping and PunkBuster.
    ///
    /// The ping is blue outside the server's limits, green under 200, yellow under 400 and red above.
    ///
    /// - Parameter node: The server.
    /// - Returns: The line, cut to 67 bytes.
    private func serverLine(_ node: ServerNode) -> String {
        let colour =
            if node.pingTime < node.minimumPing || (node.maximumPing != 0 && node.pingTime > node.maximumPing) {
                "^4"
            } else if node.pingTime < 200 {
                "^2"
            } else if node.pingTime < 400 {
                "^3"
            } else {
                "^1"
            }
        let network =
            Self.networkNames.indices.contains(Int(node.networkType))
            ? Self.networkNames[Int(node.networkType)] : nil
        return formatted(
            capacity: 68, "%-20.20s %-12.12s %2d/%2d %-8.8s %3s %s%3d ^3%s", .string(node.hostName),
            .string(node.mapName), .integer(node.clientCount), .integer(node.maximumClients),
            .string(node.gameName), .string(network), .string(colour), .integer(node.pingTime),
            .string(node.punkBuster != 0 ? "Yes" : "No"))
    }

    /// Gives the list its lines and its count, chooses the first and shows its level shot, then stores the
    /// items.
    ///
    /// - Parameters:
    ///   - items: The browser's items.
    ///   - count: The number of lines shown.
    private mutating func setListLines(_ items: inout [MenuItem], count: Int) {
        var list = items[ArenaServersPlace.list.rawValue]
        list.list.names = arenaServers.lines
        list.list.count = Int32(count)
        list.value = 0
        list.list.top = 0
        items[ArenaServersPlace.list.rawValue] = list
        updateServerPicture(&items)
        menus[.arenaServers]?.items = items
    }

    /// Returns text formatted as `Com_sprintf` formats it into a buffer of `capacity` bytes, printing a warning
    /// when it doesn't fit (`Com_sprintf`, `q_shared.c`).
    ///
    /// ```swift
    /// let name = formatted(capacity: 64, "levelshots/%s.tga", .string("Q3DM1"))
    /// ```
    ///
    /// - Parameters:
    ///   - capacity: The buffer's size, its terminating zero included.
    ///   - format: The format, as the bytecode's `vsprintf` reads it.
    ///   - arguments: The values the format reads.
    /// - Returns: The text, cut to `capacity - 1` bytes.
    func formatted(capacity: Int, _ format: String, _ arguments: QVMArgument...) -> String {
        let text = QVMFormat.format(format, arguments: arguments)
        let length = text.gameBytes.count
        if length >= capacity {
            print("Com_sprintf: overflow of %i in %i\n", .integer(Int32(length)), .integer(Int32(capacity)))
        }
        return String(gameBytes: text.gameBytes.prefix(capacity - 1))
    }
}
