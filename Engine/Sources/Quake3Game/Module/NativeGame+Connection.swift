// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Lets a client connect unless it is banned or has the wrong password, and sets up its session and
    /// configuration (`ClientConnect`, `g_client.c`).
    ///
    /// A client connects again on every map change and tournament restart; `isFirstTime` is set only when it
    /// first comes to the server, and only then is its arrival announced. Bots and the local client need no
    /// password.
    ///
    /// ```swift
    /// if let refusal = try game.connectClient(0, isFirstTime: true, isBot: false) { print(refusal) }
    /// ```
    ///
    /// - Parameters:
    ///   - number: The client's number.
    ///   - isFirstTime: Whether the client is new to the server.
    ///   - isBot: Whether the client is a bot.
    /// - Returns: Why the client is refused, or `nil` when it may connect.
    /// - Throws: `EngineError` when the server stops the module or the bot AI fails.
    mutating func connectClient(_ number: Int, isFirstTime: Bool, isBot: Bool) throws(EngineError) -> String? {
        let information = try services.userInfo(of: number)
        let address = Self.value(of: "ip", in: information)
        if isBanned(address) { return "You are banned from this server." }
        if !entities[number].shared.serverFlags.contains(.bot) && address != "localhost" {
            let password = variable(.password).text
            if !password.isEmpty && password.lowercasedASCII != "none"
                && password != Self.value(of: "password", in: information)
            {
                return "Invalid password"
            }
        }
        entities[number].client = number
        clients[number] = GameClient()
        clients[number].persistent.connection = .connecting
        if isFirstTime || level.isNewSession { try initialiseSession(of: number, userInformation: information) }
        readSession(of: number)
        if isBot {
            entities[number].shared.serverFlags.insert(.bot)
            entities[number].isInUse = true
            guard try connectBot(number, isRestart: !isFirstTime) else { return "BotConnectfailed" }
        }
        try logPrint("ClientConnect: %i\n", .integer(Int32(number)))
        try takeUserInformation(of: number)
        if isFirstTime {
            let text = QVMFormat.format("print \"%s^7 connected\n\"", .string(clients[number].persistent.netName))
            try services.sendServerCommand(text, to: nil, in: &self)
        }
        if variable(.gameType).integer >= GameType.team.rawValue
            && clients[number].session.team != Team.spectator.rawValue
        {
            try broadcastTeamChange(of: number, from: -1)
        }
        try calculateRanks()
        return nil
    }

    /// Puts a connected client into the level, at a spawn point, on every level load and team change, but not on
    /// a respawn (`ClientBegin`, `g_client.c`).
    ///
    /// The player state is cleared except its entity flags, so the teleport bit keeps toggling and the view
    /// doesn't slide through the world to the new place.
    ///
    /// - Parameter number: The client's number.
    /// - Throws: `EngineError` when spawning fails.
    mutating func beginClient(_ number: Int) throws(EngineError) {
        if entities[number].shared.isLinked { try services.unlink(handle(of: number), in: &self) }
        initialiseEntity(number)
        entities[number].touch = nil
        entities[number].pain = nil
        entities[number].client = number
        clients[number].persistent.connection = .connected
        clients[number].persistent.enterTime = level.time
        clients[number].persistent.teamState.phase = .beginning
        let flags = clients[number].playerState.entityFlags
        clients[number].playerState = PlayerState()
        clients[number].playerState.entityFlags = flags
        try spawnClient(number)
        if clients[number].session.team != Team.spectator.rawValue {
            let effect = try spawnTemporaryEntity(at: clients[number].playerState.origin, event: .teleportIn)
            entities[effect].state.clientNumber = entities[number].state.clientNumber
            if variable(.gameType).integer != GameType.tournament.rawValue {
                let text = QVMFormat.format(
                    "print \"%s^7 entered the game\n\"", .string(clients[number].persistent.netName))
                try services.sendServerCommand(text, to: nil, in: &self)
            }
        }
        try logPrint("ClientBegin: %i\n", .integer(Int32(number)))
        try calculateRanks()
    }

    /// Takes a client out of the level: its followers stop following, and a tournament player who leaves
    /// losing gives the other a win (`ClientDisconnect`, `g_client.c`).
    ///
    /// - Parameter number: The client's number.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity for what the player
    ///   drops.
    mutating func disconnectClient(_ number: Int) throws(EngineError) {
        removeQueuedBotBegin(number)
        guard entities[number].client != nil else { return }
        for other in 0..<level.maximumClients
        where clients[other].session.team == Team.spectator.rawValue
            && clients[other].session.spectatorState == SpectatorState.following.rawValue
            && clients[other].session.spectatorClient == Int32(number)
        {
            stopFollowing(other)
        }
        if clients[number].persistent.connection == .connected
            && clients[number].session.team != Team.spectator.rawValue
        {
            let effect = try spawnTemporaryEntity(at: clients[number].playerState.origin, event: .teleportOut)
            entities[effect].state.clientNumber = entities[number].state.clientNumber
            try tossItems(of: number)
        }
        try logPrint("ClientDisconnect: %i\n", .integer(Int32(number)))
        if variable(.gameType).integer == GameType.tournament.rawValue && level.intermissionTime == 0
            && level.warmUpTime == 0 && level.sortedClients[1] == Int32(number)
        {
            let winner = Int(level.sortedClients[0])
            clients[winner].session.wins &+= 1
            try takeUserInformation(of: winner)
        }
        try services.unlink(handle(of: number), in: &self)
        entities[number].state.modelIndex = 0
        entities[number].isInUse = false
        entities[number].classname = "disconnected"
        clients[number].persistent.connection = .disconnected
        clients[number].playerState[.team] = Team.free.rawValue
        clients[number].session.team = Team.free.rawValue
        try services.setConfigurationString("", at: GameConfigurationStrings.players + number, in: &self)
        try calculateRanks()
        if entities[number].shared.serverFlags.contains(.bot) { try shutDownBotClient(number, isRestart: false) }
    }
}
