// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A server in one of the browser's lists, as its answer to a ping described it (`servernode_t`,
/// `ui_servers2.c`).
///
/// ```swift
/// var node = ServerNode(address: "10.0.0.1", pingTime: maximumPing)
/// node.hostName = "NO RESPONSE"
/// ```
struct ServerNode {
    /// The address, up to 63 bytes (`adrstr`).
    var address = ""

    /// The server's name, cut to 21 bytes, without colours and in capitals (`hostname`).
    var hostName = ""

    /// The map's name, cut to 15 bytes, without colours and in capitals (`mapname`).
    var mapName = ""

    /// The players on it (`numclients`).
    var clientCount: Int32 = 0

    /// The most players it takes (`maxclients`).
    var maximumClients: Int32 = 0

    /// The ping's time in milliseconds (`pingtime`).
    var pingTime: Int32 = 0

    /// The game type, 0 to 12, 12 standing for all those past 11 (`gametype`).
    var gameType: Int32 = 0

    /// The mod's name, or the game type's, cut to 11 bytes (`gamename`).
    var gameName = ""

    /// The network, as a place in ``NativeUserInterface/networkNames`` (`nettype`).
    var networkType: Int32 = 0

    /// The ping the server wants at least, or 0 (`minPing`).
    var minimumPing: Int32 = 0

    /// The ping the server wants at most, or 0 (`maxPing`).
    var maximumPing: Int32 = 0

    /// Not 0 when the server runs PunkBuster (`bPB`).
    var punkBuster: Int32 = 0
}

/// Where a list of servers comes from (`AS_LOCAL`, `AS_MPLAYER`, `AS_GLOBAL` and `AS_FAVORITES`,
/// `ui_servers2.c`).
///
/// The raw values are those the client's `trap_LAN_*` calls take and `ui_browserMaster` holds.
///
/// ```swift
/// let source = ServerSource(rawValue: serverLists.serverType) ?? .local
/// ```
enum ServerSource: Int32, CaseIterable, Sendable {
    /// The local network.
    case local = 0

    /// Mplayer's master server, which the menu no longer offers.
    case mplayer = 1

    /// The internet's master server.
    case global = 2

    /// The favourites, the variables `server1` to `server16`.
    case favourites = 3

    /// The most servers the list keeps (`MAX_LOCALSERVERS`, `MAX_GLOBALSERVERS` and `MAX_FAVORITESERVERS`).
    var capacity: Int {
        self == .favourites ? NativeUserInterface.maximumFavourites : NativeUserInterface.maximumListedServers
    }
}

/// A line of the browser's list: the server it shows, as a list and a place in it.
///
/// It stands for the `servernode` pointer of `table_t` (`ui_servers2.c`): ``ArenaServersState/table`` holds
/// one for each line the menu fills, and ``NativeUserInterface/server(_:)`` reads the server it names.
///
/// ```swift
/// arenaServers.table[line] = ServerReference(source: .favourites, index: 0)
/// ```
struct ServerReference: Equatable {
    /// The list.
    var source: ServerSource

    /// The server's place in it.
    var index: Int
}

/// The browser's lists and choices, which last from one opening of the menu to the next (the file's statics
/// `g_localserverlist` to `g_fullservers`, `ui_servers2.c`).
///
/// ```swift
/// serverLists.lists[ServerSource.favourites.rawValue] = []
/// ```
struct ServerLists {
    /// The servers of each source, in ``ServerSource`` order (`g_localserverlist`, `g_mplayerserverlist`,
    /// `g_globalserverlist` and `g_favoriteserverlist`, with their counts).
    var lists = [[ServerNode]](repeating: [], count: ServerSource.allCases.count)

    /// The source shown, or -1 while the menu is set up (`g_servertype`).
    var serverType: Int32 = 0

    /// The game types shown: 0 all, then free for all, team deathmatch, tournament and capture the flag
    /// (`g_gametype`).
    var gameType: Int32 = 0

    /// What the list is sorted by: name, map, open places, game type or ping (`g_sortkey`).
    var sortKey: Int32 = 0

    /// Not 0 to show servers without players (`g_emptyservers`).
    var showsEmpty: Int32 = 0

    /// Not 0 to show full servers (`g_fullservers`).
    var showsFull: Int32 = 0

    /// The source shown, local for any other number (the `default` of `ArenaServers_SetType`).
    var source: ServerSource { ServerSource(rawValue: serverType) ?? .local }

    /// The servers of the source shown (`serverlist` and `numservers`).
    var current: [ServerNode] {
        get { lists[Int(source.rawValue)] }
        set { lists[Int(source.rawValue)] = newValue }
    }
}

/// A ping the browser sent and waits for (`pinglist_t`, `ui_servers2.c`).
struct PendingPing {
    /// The address pinged, or the empty string for a free slot (`adrstr`).
    var address = ""

    /// When it was sent, in the menus' time (`start`).
    var start: Int32 = 0
}

/// What the server browser keeps besides its items, cleared each time it opens (`arenaservers_t`,
/// `ui_servers2.c`).
///
/// ```swift
/// arenaServers = ArenaServersState()
/// ```
struct ArenaServersState {
    /// The pings sent (`pinglist`).
    var pings = [PendingPing](repeating: PendingPing(), count: NativeUserInterface.maximumPings)

    /// The server each line of the list shows, `nil` for a line never filled.
    ///
    /// The `servernode` of each entry of `table` in `ui_servers2.c`.
    var table = [ServerReference?](repeating: nil, count: NativeUserInterface.maximumListedServers)

    /// The text of each line of the list.
    ///
    /// The `buff` of each entry of `table` in `ui_servers2.c`.
    var lines = [String](repeating: "", count: NativeUserInterface.maximumListedServers)

    /// The servers the source knows, or -1 when the master server didn't answer (`numqueriedservers`).
    var queriedCount: Int32 = 0

    /// The next server to ping (`currentping`).
    var currentPing: Int32 = 0

    /// Whether pings are still going out or awaited (`refreshservers`).
    var isRefreshing = false

    /// The time from which the next pings may go (`nextpingtime`).
    var nextPingTime: Int32 = 0

    /// The time until which the source's count is awaited (`refreshtime`).
    var refreshTime: Int32 = 0

    /// The favourites' addresses as id's 64-byte buffers, which removing one copies only partly
    /// (`favoriteaddresses`).
    var favouriteAddresses = [[UInt8]](
        repeating: [UInt8](repeating: 0, count: NativeUserInterface.addressCapacity),
        count: NativeUserInterface.maximumFavourites)

    /// The number of favourites (`numfavoriteaddresses`).
    var favouriteAddressCount: Int32 = 0

    /// Returns a favourite's address: its buffer up to the first zero.
    ///
    /// - Parameter index: The favourite's place.
    /// - Returns: The address.
    func favouriteAddress(_ index: Int) -> String {
        String(gameBytes: favouriteAddresses[index].prefix { $0 != 0 })
    }
}
