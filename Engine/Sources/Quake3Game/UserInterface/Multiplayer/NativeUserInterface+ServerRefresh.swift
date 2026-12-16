// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Pinging the servers, taking their answers in and keeping the favourites (`ui_servers2.c`).
///
/// A refresh asks the client for the source's servers, then pings them 32 at a time each frame the browser
/// draws, putting each answer in the shown list. The favourites are the variables `server1` to `server16`;
/// those that don't answer are listed as `No Response` when the refresh ends.
extension NativeUserInterface {
    /// Adds a server that answered a ping, or replaces the last one of a full list
    /// (`ArenaServers_Insert`, `ui_servers2.c`).
    ///
    /// A server slower than ``maximumPing()`` is left out unless the favourites are shown.
    ///
    /// - Parameters:
    ///   - address: The server's address.
    ///   - information: Its answer, an info string.
    ///   - pingTime: The ping's time in milliseconds.
    mutating func insertServer(address: String, information: String, pingTime: Int32) {
        if pingTime >= maximumPing(), serverLists.source != .favourites { return }
        func value(_ key: String) -> String { NativeGame.value(of: key, in: information) }
        func cleaned(_ key: String, _ capacity: Int) -> String {
            let text = String(gameBytes: Array(value(key).gameBytes.prefix(capacity - 1))).withoutColourCodes
            return String(gameBytes: text.gameBytes.map(\.uppercasedASCII))
        }
        var node = ServerNode()
        node.address = String(gameBytes: Array(address.gameBytes.prefix(Self.addressCapacity - 1)))
        node.hostName = cleaned("hostname", 22)
        node.mapName = cleaned("mapname", 16)
        node.clientCount = value("clients").bytecodeInteger
        node.maximumClients = value("sv_maxclients").bytecodeInteger
        node.pingTime = pingTime
        node.minimumPing = value("minPing").bytecodeInteger
        node.maximumPing = value("maxPing").bytecodeInteger
        node.punkBuster = value("punkbuster").bytecodeInteger
        node.networkType = value("nettype").bytecodeInteger
        let game = value("game")
        let type = min(max(value("gametype").bytecodeInteger, 0), 12)
        node.gameType = type
        node.gameName = String(gameBytes: Array((game.isEmpty ? Self.gameNames[Int(type)] : game).gameBytes.prefix(11)))
        var list = serverLists.current
        if list.count >= serverLists.source.capacity {
            list[list.count - 1] = node
        } else {
            list.append(node)
        }
        serverLists.current = list
    }

    /// Lists each favourite that didn't answer as `No Response` (`ArenaServers_InsertFavorites`,
    /// `ui_servers2.c`).
    mutating func insertFavourites() {
        for index in 0..<Int(arenaServers.favouriteAddressCount) {
            let address = arenaServers.favouriteAddress(index)
            let favourites = serverLists.lists[Int(ServerSource.favourites.rawValue)]
            if !favourites.contains(where: { address.matchesIgnoringCase($0.address) }) {
                insertServer(address: address, information: "\\hostname\\No Response", pingTime: maximumPing())
            }
        }
    }

    /// Reads the favourites from `server1` to `server16`, keeping the answers of those already listed
    /// (`ArenaServers_LoadFavorites`, `ui_servers2.c`).
    ///
    /// Only addresses that start with a digit count. When none of them was listed before, the favourites'
    /// list is emptied so that showing it pings them.
    mutating func loadFavourites() {
        let previous = serverLists.lists[Int(ServerSource.favourites.rawValue)]
        var favourites: [ServerNode] = []
        var isFound = false
        for number in 1...Self.maximumFavourites {
            let address = Array(services.variableText("server\(number)").gameBytes.prefix(Self.addressCapacity - 1))
            guard let first = address.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) else {
                continue
            }
            var buffer = arenaServers.favouriteAddresses[favourites.count]
            buffer.replaceSubrange(0...address.count, with: address + [0])
            arenaServers.favouriteAddresses[favourites.count] = buffer
            let text = String(gameBytes: address)
            if let old = previous.first(where: { $0.address.matchesIgnoringCase(text) }) {
                favourites.append(old)
                isFound = true
            } else {
                favourites.append(ServerNode(address: text, pingTime: maximumPing()))
            }
        }
        arenaServers.favouriteAddressCount = Int32(favourites.count)
        serverLists.lists[Int(ServerSource.favourites.rawValue)] = isFound ? favourites : []
    }

    /// Removes the chosen favourite from the addresses and the list (`ArenaServers_Remove`, `ui_servers2.c`).
    ///
    /// id shifts the later addresses up by only 4 bytes for each (`sizeof(MAX_ADDRESSLENGTH)`), so the
    /// removed address's buffer takes that many bytes of the next one and the last address is lost; the same
    /// happens here.
    mutating func removeServer() {
        guard let list = menus[.arenaServers]?.items[ArenaServersPlace.list.rawValue], list.list.count > 0,
            let reference = arenaServers.table[Int(list.value)]
        else { return }
        let address = server(reference).address
        let count = Int(arenaServers.favouriteAddressCount)
        if let index = (0..<count).first(where: { arenaServers.favouriteAddress($0).matchesIgnoringCase(address) }) {
            if index < count - 1 {
                let length = (count - index - 1) * 4
                let moved = arenaServers.favouriteAddresses[index + 1].prefix(length)
                arenaServers.favouriteAddresses[index].replaceSubrange(0..<length, with: moved)
            }
            arenaServers.favouriteAddressCount -= 1
        }
        var favourites = serverLists.lists[Int(ServerSource.favourites.rawValue)]
        if reference.source == .favourites, favourites.indices.contains(reference.index) {
            favourites.remove(at: reference.index)
            serverLists.lists[Int(ServerSource.favourites.rawValue)] = favourites
        }
        arenaServers.queriedCount = arenaServers.favouriteAddressCount
        arenaServers.currentPing = arenaServers.favouriteAddressCount
    }

    /// Ends a refresh: lists the favourites that didn't answer, counts the servers, sorts them and shows them
    /// (`ArenaServers_StopRefresh`, `ui_servers2.c`).
    mutating func stopServerRefresh() {
        guard arenaServers.isRefreshing else { return }
        arenaServers.isRefreshing = false
        if serverLists.source == .favourites { insertFavourites() }
        if arenaServers.queriedCount >= 0 {
            arenaServers.currentPing = Int32(serverLists.current.count)
            arenaServers.queriedCount = Int32(serverLists.current.count)
        }
        sortServers()
        updateServerMenu()
    }

    /// Takes in the pings' answers and sends the next pings, at most every 10 milliseconds, ending the refresh
    /// when no ping is out (`ArenaServers_DoRefresh`, `ui_servers2.c`).
    ///
    /// For 5 seconds from the refresh's start the client's count of the source's servers is awaited, unless
    /// the favourites are shown. A ping slower than ``maximumPing()`` counts as an answer without information.
    ///
    /// - Throws: `EngineError` when a ping command fails.
    mutating func refreshServers() throws(EngineError) {
        let source = serverLists.source
        if realTime < arenaServers.refreshTime, source != .favourites {
            if source == .local, services.serverCount(source: source.rawValue) == 0 { return }
            if services.serverCount(source: source.rawValue) < 0 { return }
        }
        if realTime < arenaServers.nextPingTime { return }
        arenaServers.nextPingTime = realTime + 10
        takePingAnswers()
        arenaServers.queriedCount =
            source == .favourites
            ? arenaServers.favouriteAddressCount : services.serverCount(source: source.rawValue)
        for _ in 0..<Self.maximumPings where arenaServers.currentPing < arenaServers.queriedCount {
            if services.pingQueueCount() >= Int32(Self.maximumPings) { break }
            guard let slot = arenaServers.pings.firstIndex(where: { $0.address.isEmpty }) else { break }
            let address =
                source == .favourites
                ? arenaServers.favouriteAddress(Int(arenaServers.currentPing))
                : services.serverAddress(source: source.rawValue, index: arenaServers.currentPing)
            let kept = String(gameBytes: Array(address.gameBytes.prefix(Self.addressCapacity - 1)))
            arenaServers.pings[slot] = PendingPing(address: kept, start: realTime)
            try services.executeText("ping \(kept)\n", timing: .now)
            arenaServers.currentPing += 1
        }
        if services.pingQueueCount() == 0 {
            stopServerRefresh()
            return
        }
        updateServerMenu()
    }

    /// Lists each server whose ping came back or ran out of time, and frees its slots (the first loop of
    /// `ArenaServers_DoRefresh`, `ui_servers2.c`).
    private mutating func takePingAnswers() {
        let maximum = maximumPing()
        for slot in 0..<Int32(Self.maximumPings) {
            var (address, time) = services.ping(slot)
            address = String(gameBytes: Array(address.gameBytes.prefix(Self.addressCapacity - 1)))
            if address.isEmpty { continue }
            if let pending = arenaServers.pings.firstIndex(where: { address.matchesIgnoringCase($0.address) }) {
                if time == 0 {
                    time = realTime - arenaServers.pings[pending].start
                    if time < maximum { continue }
                }
                var information = ""
                if time > maximum {
                    time = maximum
                } else {
                    information = services.pingInformation(slot)
                }
                insertServer(address: address, information: information, pingTime: time)
                arenaServers.pings[pending].address = ""
            }
            services.clearPing(slot)
        }
    }

    /// Starts a refresh: forgets the shown source's servers and the pings, then asks the client for the local
    /// servers or the master server for the internet's (`ArenaServers_StartRefresh`, `ui_servers2.c`).
    ///
    /// The master server is asked for the chosen game type and for empty and full servers if they are shown,
    /// with `debug_protocol` or else `protocol` as the protocol.
    ///
    /// - Throws: `EngineError` when queuing the command fails.
    mutating func startServerRefresh() throws(EngineError) {
        serverLists.current = []
        for slot in 0..<Self.maximumPings {
            arenaServers.pings[slot].address = ""
            services.clearPing(Int32(slot))
        }
        arenaServers.isRefreshing = true
        arenaServers.currentPing = 0
        arenaServers.nextPingTime = 0
        arenaServers.queriedCount = 0
        arenaServers.refreshTime = realTime + 5000
        updateServerMenu()
        let source = serverLists.source
        if source == .local {
            try services.executeText("localservers\n", timing: .append)
            return
        }
        guard source == .global || source == .mplayer else { return }
        let gameType = menus[.arenaServers]?.items[ArenaServersPlace.gameType.rawValue].value ?? 0
        let types = [1: " ffa", 2: " team", 3: " tourney", 4: " ctf"]
        var arguments = types[Int(gameType)] ?? ""
        if serverLists.showsEmpty != 0 { arguments += " empty" }
        if serverLists.showsFull != 0 { arguments += " full" }
        let master = source == .global ? 0 : 1
        let protocolName = String(gameBytes: Array(services.variableText("debug_protocol").gameBytes.prefix(31)))
        let version =
            protocolName.isEmpty ? String(Int32(truncating: services.variableValue("protocol"))) : protocolName
        try services.executeText("globalservers \(master) \(version)\(arguments)\n", timing: .append)
    }

    /// Writes the favourites back to `server1` to `server16`, emptying those past the last
    /// (`ArenaServers_SaveChanges`, `ui_servers2.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    func saveFavourites() throws(EngineError) {
        for number in 1...Self.maximumFavourites {
            let address =
                number <= arenaServers.favouriteAddressCount ? arenaServers.favouriteAddress(number - 1) : ""
            try services.setVariable("server\(number)", to: address)
        }
    }

    /// Shows another source: the servers it already has, or a refresh when it has none
    /// (`ArenaServers_SetType`, `ui_servers2.c`).
    ///
    /// The remove button shows only for the favourites, and the status line asks for a refresh.
    ///
    /// - Parameter type: The source's number, local for one out of range.
    /// - Throws: `EngineError` when queuing the refresh's command fails.
    mutating func setServerSource(_ type: Int32) throws(EngineError) {
        guard serverLists.serverType != type else { return }
        serverLists.serverType = type
        let remove = ArenaServersPlace.remove.rawValue
        if serverLists.source == .favourites {
            menus[.arenaServers]?.items[remove].flags.subtract([.inactive, .hidden])
        } else {
            menus[.arenaServers]?.items[remove].flags.formUnion([.inactive, .hidden])
        }
        if serverLists.current.isEmpty {
            try startServerRefresh()
        } else {
            arenaServers.currentPing = Int32(serverLists.current.count)
            arenaServers.queriedCount = Int32(serverLists.current.count)
            updateServerMenu()
        }
        menus[.arenaServers]?.items[ArenaServersPlace.status.rawValue].text.string = "hit refresh to update"
    }
}
