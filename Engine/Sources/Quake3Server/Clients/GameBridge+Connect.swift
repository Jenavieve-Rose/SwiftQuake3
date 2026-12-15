// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// How clients join: a connection request, the settings it carries, and the clients a new level takes over
/// (`sv_client.c`, `sv_init.c`).
extension GameBridge {
    /// Gives a client a slot, or tells it why not (`SV_DirectConnect`, `sv_client.c`).
    ///
    /// A client that asks again from the same address and port identifier, or the same address and port, gets
    /// its old slot back, but not sooner than `sv_reconnectlimit` seconds after it last connected. As id compares
    /// loopback addresses with port 0 on both sides, the server has at most one loopback client. A client from
    /// the network needs the challenge it was given; Phase 15 gives challenges (15.2), so until then every such
    /// client is refused, as id refuses one without a challenge. The game can refuse the client too; otherwise it
    /// gets `connectResponse` and waits for the game state.
    ///
    /// ```swift
    /// try bridge.connect(ConnectionRequest(info: info), from: .loopback, in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - request: The request, with the client's settings, protocol, port identifier and challenge.
    ///   - address: Where it came from.
    ///   - game: The game module, which is asked whether the client may connect.
    /// - Throws: `EngineError.fatal` when a local client finds every slot taken by people, and `EngineError` when
    ///   the module fails.
    func connect<Game: GameModule & ~Copyable>(
        _ request: ConnectionRequest, from address: NetworkAddress, in game: inout Game
    ) throws(EngineError) {
        printDeveloper("SVC_DirectConnect ()\n")
        let version = NetworkProtocol.version68.rawValue
        guard request.version == version else {
            send(.print("Server uses protocol version \(version).\n"), to: address)
            printDeveloper("    rejected connect from version \(request.version)\n")
            return
        }
        let existing = clients.indices.first { isConnection(clients[$0], from: address, port: request.port) }
        if let existing, time &- clients[existing].lastConnectTime < variables.integer("sv_reconnectlimit") &* 1000 {
            printDeveloper("\(address):reconnect rejected : too soon\n")
            return
        }
        guard address == .loopback else {
            send(.print("No or bad challenge for address.\n"), to: address)
            return
        }
        var userInfo = request.info
        set("localhost", forKey: "ip", in: &userInfo)
        let slot: Int
        if let existing {
            print("\(address):reconnect\n")
            slot = existing
        } else {
            guard let free = try freeSlot(for: userInfo, from: address, in: &game) else { return }
            slot = free
        }
        try admit(to: slot, from: address, request: request, userInfo: userInfo, in: &game)
    }

    /// Returns `true` if a slot is the connection of a request; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - client: The slot.
    ///   - address: Where the request came from.
    ///   - port: The port identifier the request gave.
    /// - Returns: Whether the slot is in use from the same address, with the same identifier or port.
    private func isConnection(_ client: ServerClient, from address: NetworkAddress, port: UInt16) -> Bool {
        client.connection != .free && client.address.hasSameHost(as: address)
            && (client.channel.channel.port == port || client.address == address)
    }

    /// Returns the first free slot a new client may have, or `nil` after refusing it.
    ///
    /// The first `sv_privateClients` slots are for clients whose `password` is `sv_privatePassword`. When every
    /// slot is taken, a local client takes the last one if all are bots; a client from the network is told the
    /// server is full.
    ///
    /// - Parameters:
    ///   - userInfo: The client's settings.
    ///   - address: Where it asked from.
    ///   - game: The game module, which is told of a bot dropped to make room.
    /// - Returns: The slot's number, or `nil`.
    /// - Throws: `EngineError.fatal` when a local client finds a slot that isn't a bot's, and `EngineError` when
    ///   the module fails.
    private func freeSlot<Game: GameModule & ~Copyable>(
        for userInfo: InfoString, from address: NetworkAddress, in game: inout Game
    ) throws(EngineError) -> Int? {
        let isPrivate = (userInfo.value(forKey: "password") ?? "") == variables.string("sv_privatePassword")
        let first = isPrivate ? 0 : min(max(Int(variables.integer("sv_privateClients")), 0), clients.count)
        if let free = clients.indices[first...].first(where: { clients[$0].connection == .free }) { return free }
        guard address == .loopback else {
            send(.print("Server is full.\n"), to: address)
            printDeveloper("Rejected a connection.\n")
            return nil
        }
        let bots = clients.indices[first...].count { clients[$0].address == .bot }
        guard bots >= clients.count - first, let last = clients.indices.last else {
            throw .fatal("server is full on local connect\n")
        }
        try dropClient(last, reason: "only bots on server", in: &game)
        return last
    }

    /// Makes a slot the new connection of a client, and asks the game whether it may stay.
    ///
    /// - Parameters:
    ///   - slot: The slot's number.
    ///   - address: Where the client asked from.
    ///   - request: The client's request.
    ///   - userInfo: The client's settings, with its address.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    private func admit<Game: GameModule & ~Copyable>(
        to slot: Int, from address: NetworkAddress, request: ConnectionRequest, userInfo: InfoString,
        in game: inout Game
    ) throws(EngineError) {
        clients[slot] = ServerClient(address: address, port: request.port, challenge: request.challenge)
        clients[slot].hasEntity = true
        clients[slot].userInfo = String(gameBytes: userInfo.text.gameBytes.prefix(ServerClient.userInfoCapacity - 1))
        if let reason = try game.connect(client: slot, isFirstTime: true, isBot: false) {
            send(.print("\(reason)\n"), to: address)
            printDeveloper("Game rejected a connection: \(reason).\n")
            return
        }
        userInfoChanged(slot)
        send(.connectionResponse(challenge: nil), to: address)
        printDeveloper("Going from CS_FREE to CS_CONNECTED for \(clients[slot].name)\n")
        clients[slot].connection = .connected
        clients[slot].nextSnapshotTime = time
        clients[slot].lastPacketTime = time
        clients[slot].lastConnectTime = time
        // The client's first packet is for another level and comes after no game state, so it gets one.
        clients[slot].gamestateMessageNum = -1
        let connected = clients.count { $0.connection >= .connected }
        if connected == 1 || connected == clients.count { requestHeartbeat() }
    }

    /// Reads a client's name, rate, handicap and snapshots from its settings (`SV_UserinfoChanged`,
    /// `sv_client.c`).
    ///
    /// A client on the same network as the server isn't held to a rate, unless `sv_lanForceRate` is 0 or the
    /// server is public on the internet (`dedicated 2`). Otherwise the rate is kept from 1,000 to 90,000 bytes a
    /// second, 3,000 when the client gives none. A handicap outside 1 to 100, or longer than four characters,
    /// becomes 100. A client gets 1 to 30 snapshots a second, 20 when it asks for none. The settings always keep
    /// the client's address under `ip`, which the game's bans read.
    ///
    /// - Parameter client: The client's number.
    func userInfoChanged(_ client: Int) {
        var info = (try? InfoString(clients[client].userInfo)) ?? InfoString()
        let name = info.value(forKey: "name") ?? ""
        clients[client].name = String(gameBytes: name.gameBytes.prefix(ServerClient.nameCapacity - 1))
        let address = clients[client].address
        if isLocalNetwork(address), variables.integer("dedicated") != 2, variables.integer("sv_lanForceRate") == 1 {
            clients[client].rate = Self.localNetworkRate
        } else if let rate = info.value(forKey: "rate"), !rate.isEmpty {
            clients[client].rate = min(max(rate.integerPrefix, 1000), 90000)
        } else {
            clients[client].rate = 3000
        }
        if let handicap = info.value(forKey: "handicap"), !handicap.isEmpty {
            let number = handicap.integerPrefix
            if number <= 0 || number > 100 || handicap.gameBytes.count > 4 { set("100", forKey: "handicap", in: &info) }
        }
        if let snaps = info.value(forKey: "snaps"), !snaps.isEmpty {
            clients[client].snapshotMsec = 1000 / min(max(snaps.integerPrefix, 1), 30)
        } else {
            clients[client].snapshotMsec = 50
        }
        if (info.value(forKey: "ip") ?? "").isEmpty {
            set(address == .loopback ? "localhost" : address.description, forKey: "ip", in: &info)
        }
        clients[client].userInfo = info.text
    }

    /// Connects again the clients that were connected to the last level (`SV_SpawnServer`, `sv_init.c`).
    ///
    /// A client the module turns away is dropped. A person waits for the new game state; a bot goes straight into
    /// the game, or is dropped when the new level wants no bots.
    ///
    /// - Parameters:
    ///   - isKillingBots: Whether bots are dropped rather than kept.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func reconnectClients<Game: GameModule & ~Copyable>(killingBots isKillingBots: Bool, in game: inout Game)
        throws(EngineError)
    {
        for client in clients.indices where clients[client].connection >= .connected {
            let isBot = clients[client].address == .bot
            if isBot, isKillingBots {
                try dropClient(client, reason: "", in: &game)
                continue
            }
            if let reason = try game.connect(client: client, isFirstTime: false, isBot: isBot) {
                try dropClient(client, reason: reason, in: &game)
            } else if !isBot {
                clients[client].connection = .connected
            } else {
                clients[client].connection = .active
                setEntityNumber(of: client, in: &game)
                clients[client].hasEntity = true
                clients[client].deltaMessage = -1
                clients[client].nextSnapshotTime = time
                try game.begin(client: client)
            }
        }
    }

    /// Returns `true` if an address is on the same network as the server; otherwise, `false` (`Sys_IsLANAddress`).
    ///
    /// For now only the loopback is: id also counts an address that shares its network with one of the machine's
    /// own, which Phase 15 reads (15.1).
    ///
    /// - Parameter address: The address.
    /// - Returns: Whether it is local.
    func isLocalNetwork(_ address: NetworkAddress) -> Bool { address == .loopback }

    /// Sets a key in an info string, or prints why it can't (`Info_SetValueForKey`).
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - key: The key.
    ///   - info: The info string.
    private func set(_ value: String, forKey key: String, in info: inout InfoString) {
        do { try info.setValue(value, forKey: key) } catch { print(error.message) }
    }

    /// Makes the next frame send a heartbeat to the master servers (`SV_Heartbeat_f`, `sv_ccmds.c`).
    func requestHeartbeat() { nextHeartbeatTime = -9_999_999 }

    /// The rate of a client on the same network, which is not held back (`SV_UserinfoChanged`).
    private static let localNetworkRate: Int32 = 99999
}
