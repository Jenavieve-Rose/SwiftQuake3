// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Runs `give`: health, weapons, ammunition, armour, an award, `all` of the first four, or an item by its
    /// pickup name (`Cmd_Give_f`, `g_cmds.c`).
    ///
    /// An item is spawned on the player and touched at once; if the player can't take it, it goes.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module or the item can't be spawned or taken.
    mutating func runGive(_ number: Int) throws(EngineError) {
        guard try cheatsAllowed(for: number), let client = entities[number].client else { return }
        let name = concatenatedArguments(from: 1).lowercasedASCII
        let isAll = name == "all"
        if isAll || name == "health" {
            entities[number].health = clients[client].playerState[.maximumHealth]
            if !isAll { return }
        }
        if isAll || name == "weapons" {
            clients[client].playerState[.weapons] =
                (1 << Weapon.count) - 1 - (1 << Weapon.grapplingHook.rawValue) - (1 << Weapon.none.rawValue)
            if !isAll { return }
        }
        if isAll || name == "ammo" {
            clients[client].playerState.ammunition = SIMD16(repeating: 999)
            if !isAll { return }
        }
        if isAll || name == "armor" {
            clients[client].playerState[.armour] = 200
            if !isAll { return }
        }
        let awards: [String: PersistentStatistic] = [
            "excellent": .excellentCount, "impressive": .impressiveCount, "gauntletaward": .gauntletFragCount,
            "defend": .defendCount, "assist": .assistCount,
        ]
        if let award = awards[name] {
            clients[client].playerState[award] &+= 1
            return
        }
        guard !isAll, let index = GameItem.index(named: name) else { return }
        let item = try spawn()
        entities[item].state.origin = entities[number].shared.origin
        entities[item].classname = GameItem.all[index].className
        try spawnItem(item, item: index)
        try finishSpawningItem(item)
        try touchItem(item, by: number)
        if entities[item].isInUse { try freeEntity(item) }
    }

    /// Runs `team`: says which team the client is on, or moves it to another, at most once in five seconds
    /// (`Cmd_Team_f`, `g_cmds.c`).
    ///
    /// A tournament player who leaves the game this way loses.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``setTeam(of:to:)`` does.
    mutating func runTeam(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if services.argumentCount != 2 {
            let names: [Int32: String] = [
                Team.blue.rawValue: "Blue team", Team.red.rawValue: "Red team", Team.free.rawValue: "Free team",
                Team.spectator.rawValue: "Spectator team",
            ]
            if let name = names[clients[client].session.team] {
                try services.sendServerCommand("print \"\(name)\n\"", to: number, in: &self)
            }
            return
        }
        if clients[client].switchTeamTime > level.time {
            let text = "print \"May not switch teams more than once per 5 seconds.\n\""
            try services.sendServerCommand(text, to: number, in: &self)
            return
        }
        if variable(.gameType).integer == GameType.tournament.rawValue
            && clients[client].session.team == Team.free.rawValue
        {
            clients[client].session.losses &+= 1
        }
        try setTeam(of: client, to: argument(1, capacity: Self.tokenCapacity))
        clients[client].switchTeamTime = level.time &+ 5000
    }

    /// Runs `follow`: with a player's number or name, follows that player as a spectator; without, stops
    /// following (`Cmd_Follow_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``setTeam(of:to:)`` does.
    mutating func runFollow(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if services.argumentCount != 2 {
            if clients[client].session.spectatorState == SpectatorState.following.rawValue { stopFollowing(number) }
            return
        }
        guard let target = try clientNumber(from: argument(1, capacity: Self.tokenCapacity), for: number),
            target != client, clients[target].session.team != Team.spectator.rawValue
        else { return }
        if variable(.gameType).integer == GameType.tournament.rawValue
            && clients[client].session.team == Team.free.rawValue
        {
            clients[client].session.losses &+= 1
        }
        if clients[client].session.team != Team.spectator.rawValue { try setTeam(of: client, to: "spectator") }
        clients[client].session.spectatorState = SpectatorState.following.rawValue
        clients[client].session.spectatorClient = Int32(target)
    }

    /// Returns the connected client a number or a name names, or `nil` after telling the asker why there is
    /// none (`ClientNumberFromString`, `g_cmds.c`).
    ///
    /// Text that starts with a digit is a number; anything else is compared with each name without case or
    /// colours.
    ///
    /// - Parameters:
    ///   - text: The number or the name.
    ///   - asker: The entity that asks, which hears the reason.
    /// - Returns: The client's number.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func clientNumber(from text: String, for asker: Int) throws(EngineError) -> Int? {
        if let first = text.gameBytes.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) {
            let number = QVMLibrary.integer(from: text)
            guard number >= 0, number < Int32(level.maximumClients) else {
                let reply = QVMFormat.format("print \"Bad client slot: %i\n\"", .integer(number))
                try services.sendServerCommand(reply, to: asker, in: &self)
                return nil
            }
            guard clients[Int(number)].persistent.connection == .connected else {
                let reply = QVMFormat.format("print \"Client %i is not active\n\"", .integer(number))
                try services.sendServerCommand(reply, to: asker, in: &self)
                return nil
            }
            return Int(number)
        }
        let wanted = Self.sanitized(text)
        for number in 0..<level.maximumClients
        where clients[number].persistent.connection == .connected
            && Self.sanitized(clients[number].persistent.netName) == wanted
        {
            return number
        }
        let reply = QVMFormat.format("print \"User %s is not on the server\n\"", .string(text))
        try services.sendServerCommand(reply, to: asker, in: &self)
        return nil
    }

    /// Returns text without colour codes or control characters, in lower case (`SanitizeString`, `g_cmds.c`).
    ///
    /// id skips two bytes at an escape byte (27), not at a caret; a byte from 0x80 up is a negative `char`,
    /// below 32, so it is dropped too.
    ///
    /// ```swift
    /// NativeGame.sanitized("Sarge\u{1B}1X")   // "sarge"
    /// ```
    ///
    /// - Parameter text: The text.
    /// - Returns: The plain text.
    static func sanitized(_ text: String) -> String {
        let bytes = text.gameBytes
        var plain: [UInt8] = []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 27 {
                index += 2
                continue
            }
            index += 1
            if byte < 32 || byte >= 0x80 { continue }
            plain.append((UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte)
        }
        return String(gameBytes: plain)
    }
}
