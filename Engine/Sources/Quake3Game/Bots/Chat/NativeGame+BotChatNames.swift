// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotRandomOpponentName`, `BotMapTitle`, `BotWeaponNameForMeansOfDeath`,
// `BotRandomWeaponName`)

import Quake3Foundation

extension NativeGame {
    /// The size of the buffer `BotMapTitle` copies the map's name into, with its zero byte (`mapname[128]`).
    private static let chatMapTitleCapacity = 128

    /// The size of the buffer `BotMapTitle` reads the server's information string into (`info[1024]`).
    private static let chatServerInformationCapacity = 1024

    /// Returns the simple name of a playing opponent of a bot, chosen at random (`BotRandomOpponentName`,
    /// `ai_chat.c`).
    ///
    /// The opponents are the playing clients other than the bot and its team. The draw happens even when there
    /// are none, and id's count-down picks the first opponent for both a draw of 0 and 1: with no opponent the
    /// name is client 0's.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The name, cut to 31 bytes.
    /// - Throws: `EngineError` when the engine or a later chunk's call fails.
    mutating func randomChatOpponentName(_ client: Int) throws(EngineError) -> String {
        let limit = min(Int(services.variableInteger("sv_maxclients")), Self.clientLimit)
        var opponents: [Int] = []
        for other in 0..<max(limit, 0) where other != client {
            let information = try services.configurationString(at: GameConfigurationStrings.players + other)
            if information.isEmpty || Self.value(of: "n", in: information).isEmpty { continue }
            if QVMLibrary.integer(from: Self.value(of: "t", in: information)) == Team.spectator.rawValue { continue }
            if try isSameTeam(client, entity: other) { continue }
            opponents.append(other)
        }
        var count = Int32(random.fraction() * Float(opponents.count))
        for opponent in opponents {
            count -= 1
            if count <= 0 { return try easyClientName(opponent, capacity: Self.chatNameCapacity) }
        }
        return try easyClientName(opponents.first ?? 0, capacity: Self.chatNameCapacity)
    }

    /// Returns the name of the map being played, from the server's information string (`BotMapTitle`,
    /// `ai_chat.c`).
    ///
    /// - Returns: The `mapname` value, cut to 127 bytes.
    func chatMapTitle() -> String {
        let information = Self.truncated(services.serverInformation(), to: Self.chatServerInformationCapacity)
        return Self.truncated(Self.value(of: "mapname", in: information), to: Self.chatMapTitleCapacity)
    }

    /// Returns the name a chat gives the weapon of a means of death (`BotWeaponNameForMeansOfDeath`,
    /// `ai_chat.c`).
    ///
    /// The splash of a weapon has the weapon's name. *Team Arena*'s weapons wait for Phase 17.
    ///
    /// ```swift
    /// NativeGame.chatWeaponName(forMeansOfDeath: MethodOfDeath.rocketSplash.rawValue)  // "Rocket Launcher"
    /// ```
    ///
    /// - Parameter means: The means of death, a `MOD_*` number.
    /// - Returns: The weapon's name, or `[unknown weapon]` for anything that isn't a weapon.
    static func chatWeaponName(forMeansOfDeath means: Int32) -> String {
        switch MethodOfDeath(rawValue: means) {
        case .shotgun: "Shotgun"
        case .gauntlet: "Gauntlet"
        case .machineGun: "Machinegun"
        case .grenade, .grenadeSplash: "Grenade Launcher"
        case .rocket, .rocketSplash: "Rocket Launcher"
        case .plasma, .plasmaSplash: "Plasmagun"
        case .railgun: "Railgun"
        case .lightning: "Lightning Gun"
        case .bfg, .bfgSplash: "BFG10K"
        case .grapple: "Grapple"
        default: "[unknown weapon]"
        }
    }

    /// Returns the name of one of the base game's nine weapons, chosen at random (`BotRandomWeaponName`,
    /// `ai_chat.c`).
    ///
    /// id scales the draw by 8.9 in single precision and truncates it, so the BFG10K comes up a little less
    /// often than the others.
    ///
    /// ```swift
    /// var random = GameRandom(seed: 1)
    /// let weapon = NativeGame.randomChatWeaponName(using: &random)
    /// ```
    ///
    /// - Parameter random: The game's random numbers, which give one draw.
    /// - Returns: The weapon's name.
    static func randomChatWeaponName(using random: inout GameRandom) -> String {
        switch Int32(random.fraction() * 8.9) {
        case 0: "Gauntlet"
        case 1: "Shotgun"
        case 2: "Machinegun"
        case 3: "Grenade Launcher"
        case 4: "Rocket Launcher"
        case 5: "Plasmagun"
        case 6: "Railgun"
        case 7: "Lightning Gun"
        default: "BFG10K"
        }
    }
}
