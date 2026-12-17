// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_team.c (`BotNumTeamMates`, `BotClientTravelTimeToGoal`, `BotSortTeamMatesByBaseTravelTime`,
// `BotSetTeamMateTaskPreference`, `BotGetTeamMateTaskPreference`, `BotSortTeamMatesByTaskPreference`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns the client numbers of a bot's team mates in the game, itself included, in client order.
    ///
    /// A team mate is a client with a configuration string and a name that isn't a spectator and is on the bot's
    /// team, as `BotNumTeamMates`, `BotSortTeamMatesByBaseTravelTime` and `BotTeamOrders` count them.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The client numbers.
    /// - Throws: `EngineError` when a configuration string can't be read.
    func teammatesInGame(_ client: Int) throws(EngineError) -> [Int] {
        var mates: [Int] = []
        for other in 0..<namedClientSlots {
            let info = try services.configurationString(at: GameConfigurationStrings.players + other)
            guard !info.isEmpty, !Self.value(of: "n", in: info).isEmpty else { continue }
            guard QVMLibrary.integer(from: Self.value(of: "t", in: info)) != Team.spectator.rawValue else { continue }
            if try isSameTeam(client, entity: other) { mates.append(other) }
        }
        return mates
    }

    /// Returns the number of a bot's team mates in the game, itself included (`BotNumTeamMates`, `ai_team.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The count.
    /// - Throws: `EngineError` when a configuration string can't be read.
    func teammateCount(_ client: Int) throws(EngineError) -> Int32 {
        Int32(try teammatesInGame(client).count)
    }

    /// Returns a bot's team mates sorted by travel time to the bot's own flag, nearest first, keeping client order
    /// between equal times (`BotSortTeamMatesByBaseTravelTime`, `ai_team.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The client numbers.
    /// - Throws: `EngineError` when a library call fails.
    mutating func teammatesByBaseTravelTime(_ client: Int) throws(EngineError) -> [Int] {
        let base = try botTeam(client) == .red ? bots.redFlag : bots.blueFlag
        var mates: [Int] = []
        var times: [Int32] = []
        for mate in try teammatesInGame(client) {
            let time = try travelTime(of: mate, to: base)
            let index = times.firstIndex { time < $0 } ?? times.count
            times.insert(time, at: index)
            mates.insert(mate, at: index)
        }
        return mates
    }

    /// Returns how long a client takes to reach a goal by the default ways of travel, or 1 when the client is in
    /// no area (`BotClientTravelTimeToGoal`, `ai_team.c`).
    ///
    /// - Parameters:
    ///   - player: The client number.
    ///   - goal: The goal.
    /// - Returns: The time in hundredths of a second, 0 when the goal can't be reached.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func travelTime(of player: Int, to goal: BotGoal) throws(EngineError) -> Int32 {
        let origin = botClientState(player)?.origin ?? .zero
        let area = try botPointArea(origin)
        guard area != 0 else { return 1 }
        return try areaTravelTime(
            from: area, origin: origin, to: goal.area, travelFlags: AASRouteFlags.default.rawValue)
    }

    /// Returns the team task a team mate said it prefers, while it is still the same player
    /// (`BotGetTeamMateTaskPreference`, `ai_team.c`).
    ///
    /// The preference is shared by all bots, and forgotten when another player takes the team mate's client
    /// number.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - teammate: The team mate's client number.
    /// - Returns: The preference, empty when unknown.
    /// - Throws: `EngineError` when a name can't be read.
    func teammateTaskPreference(_ client: Int, teammate: Int) throws(EngineError) -> TeamTaskPreference {
        let entry = bots.ctfTaskPreferences[teammate]
        guard !entry.preference.isEmpty else { return [] }
        let name = try clientName(teammate, capacity: Self.nameCapacity)
        return name.matchesIgnoringCase(entry.name) ? entry.preference : []
    }

    /// Remembers the team task a team mate prefers, with its name (`BotSetTeamMateTaskPreference`, `ai_team.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - teammate: The team mate's client number.
    ///   - preference: The preference.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func setTeammateTaskPreference(_ client: Int, teammate: Int, preference: TeamTaskPreference)
        throws(EngineError)
    {
        bots.ctfTaskPreferences[teammate].preference = preference
        bots.ctfTaskPreferences[teammate].name = try clientName(teammate, capacity: Self.nameCapacity)
    }

    /// Returns team mates reordered by the task each prefers: defenders first, then those with no preference, then
    /// attackers, each group in the order given (`BotSortTeamMatesByTaskPreference`, `ai_team.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mates: The team mates' client numbers.
    /// - Returns: The reordered client numbers.
    /// - Throws: `EngineError` when a name can't be read.
    func teammatesByTaskPreference(_ client: Int, _ mates: [Int]) throws(EngineError) -> [Int] {
        var defenders: [Int] = []
        var attackers: [Int] = []
        var roamers: [Int] = []
        for mate in mates {
            let preference = try teammateTaskPreference(client, teammate: mate)
            if preference.contains(.defender) {
                defenders.append(mate)
            } else if preference.contains(.attacker) {
                attackers.append(mate)
            } else {
                roamers.append(mate)
            }
        }
        return defenders + roamers + attackers
    }
}
