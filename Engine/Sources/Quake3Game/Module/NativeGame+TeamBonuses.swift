// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The points for fragging the enemy flag carrier (`CTF_FRAG_CARRIER_BONUS`, `g_team.h`).
    static let carrierFragBonus: Int32 = 2

    /// The points for fragging someone who lately hurt the team's carrier (`CTF_CARRIER_DANGER_PROTECT_BONUS`).
    static let carrierDangerBonus: Int32 = 2

    /// The points for a frag near the team's carrier (`CTF_CARRIER_PROTECT_BONUS`).
    static let carrierProtectBonus: Int32 = 1

    /// The points for a frag near the team's flag (`CTF_FLAG_DEFENSE_BONUS`).
    static let flagDefenceBonus: Int32 = 1

    /// How near a flag or carrier a frag counts as defending it, in units (`CTF_TARGET_PROTECT_RADIUS` and
    /// `CTF_ATTACKER_PROTECT_RADIUS`).
    static let protectRadius: Float = 1000

    /// How long after hurting a carrier its hurter is worth the danger bonus, in milliseconds
    /// (`CTF_CARRIER_DANGER_PROTECT_TIMEOUT`).
    static let carrierDangerTimeout: Float = 8000

    /// The bit of `PERS_PLAYEREVENTS` that a frag close to scoring turns over for both players
    /// (`PLAYEREVENT_HOLYSHIT`, `bg_public.h`).
    static let almostScoredEvent: Int32 = 0x4

    /// Gives the attacker one bonus, the first that applies, for a frag in a team game: fragging the enemy
    /// carrier, fragging someone who hurt its own carrier, defending its flag, or defending its carrier
    /// (`Team_FragBonuses`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - target: The player that died.
    ///   - attacker: The entity that killed it.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity.
    mutating func awardFragBonuses(target: Int, attacker: Int) throws(EngineError) {
        guard let victim = entities[target].client, let killer = entities[attacker].client, target != attacker,
            !areTeamMates(target, attacker)
        else { return }
        let team = clients[victim].session.team
        let otherTeam =
            team == Team.red.rawValue ? Team.blue.rawValue : team == Team.blue.rawValue ? Team.red.rawValue : team
        let isRed = team == Team.red.rawValue
        let flag = Int((isRed ? Powerup.redFlag : .blueFlag).rawValue)
        let enemyFlag = Int((isRed ? Powerup.blueFlag : .redFlag).rawValue)
        let origin = entities[target].shared.origin
        if clients[victim].playerState.powerups[enemyFlag] != 0 {
            clients[killer].persistent.teamState.lastCarrierFragTime = Float(level.time)
            try addScore(to: attacker, at: origin, Self.carrierFragBonus)
            clients[killer].persistent.teamState.carrierFrags &+= 1
            let name = clients[killer].persistent.netName
            let message = QVMFormat.format(
                "%s^7 fragged %s's flag carrier!\n", .string(name), .string(teamName(Team(rawValue: team) ?? .free)))
            try printMessage(message, to: nil)
            for number in 0..<max(level.maximumClients, 0) where entities[number].isInUse {
                if let client = entities[number].client, clients[client].session.team == otherTeam {
                    clients[client].persistent.teamState.lastCarrierHurtTime = 0
                }
            }
            return
        }
        let hurt = clients[victim].persistent.teamState.lastCarrierHurtTime
        if hurt != 0 && Float(level.time) - hurt < Self.carrierDangerTimeout {
            try addScore(to: attacker, at: origin, Self.carrierDangerBonus)
            clients[killer].persistent.teamState.carrierDefences &+= 1
            clients[victim].persistent.teamState.lastCarrierHurtTime = 0
            defend(killer)
            return
        }
        try awardDefence(target: target, attacker: attacker, flag: flag)
    }

    /// Gives the attacker its bonus for a frag near its own flag at base or near its team's carrier (the end of
    /// `Team_FragBonuses`, `g_team.c`).
    ///
    /// id measures the attacker's distance from the carrier with the vector from the flag, as its second
    /// subtraction overwrites the first; that is kept.
    ///
    /// - Parameters:
    ///   - target: The player that died.
    ///   - attacker: The player that killed it.
    ///   - flag: The powerup of the target's team's flag, which the attacker's carrier holds.
    /// - Throws: `EngineError` when the server can't test visibility or there is no free entity.
    private mutating func awardDefence(target: Int, attacker: Int, flag: Int) throws(EngineError) {
        guard let victim = entities[target].client, let killer = entities[attacker].client else { return }
        let name: String
        switch clients[killer].session.team {
        case Team.red.rawValue: name = "team_CTF_redflag"
        case Team.blue.rawValue: name = "team_CTF_blueflag"
        default: return
        }
        var carrier: Int?
        for number in 0..<max(level.maximumClients, 0) where entities[number].isInUse {
            if let client = entities[number].client, clients[client].playerState.powerups[flag] != 0 {
                carrier = number
                break
            }
        }
        var base = find(name, after: nil, in: \.classname)
        while let flagEntity = base, entities[flagEntity].flags & Self.droppedItemFlag != 0 {
            base = find(name, after: flagEntity, in: \.classname)
        }
        guard let base else { return }
        let targetOrigin = entities[target].shared.origin
        let attackerOrigin = entities[attacker].shared.origin
        let flagOrigin = entities[base].shared.origin
        let isEnemy = clients[killer].session.team != clients[victim].session.team
        let fromFlag = (attackerOrigin - flagOrigin).length
        // The visibility tests have no side effects, so testing both is the same as id's short circuit.
        let nearFlag = try isNear(targetOrigin, flagOrigin, distance: (targetOrigin - flagOrigin).length)
        let attackerNearFlag = try isNear(attackerOrigin, flagOrigin, distance: fromFlag)
        if isEnemy && (nearFlag || attackerNearFlag) {
            try addScore(to: attacker, at: targetOrigin, Self.flagDefenceBonus)
            clients[killer].persistent.teamState.baseDefences &+= 1
            defend(killer)
            return
        }
        guard let carrier, carrier != attacker else { return }
        let carrierOrigin = entities[carrier].shared.origin
        let nearCarrier = try isNear(targetOrigin, carrierOrigin, distance: (attackerOrigin - carrierOrigin).length)
        let attackerNearCarrier = try isNear(attackerOrigin, carrierOrigin, distance: fromFlag)
        if isEnemy && (nearCarrier || attackerNearCarrier) {
            try addScore(to: attacker, at: targetOrigin, Self.carrierProtectBonus)
            clients[killer].persistent.teamState.carrierDefences &+= 1
            defend(killer)
        }
    }

    /// Returns `true` if `distance` is inside the protect radius and `point` is in the potentially visible set of
    /// `centre`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - point: The player's origin.
    ///   - centre: The flag's or carrier's origin.
    ///   - distance: The distance to test, which id doesn't always measure from `point`.
    /// - Returns: Whether the frag counts as a defence.
    /// - Throws: `EngineError` when the server can't test visibility.
    private func isNear(_ point: Vector3, _ centre: Vector3, distance: Float) throws(EngineError) -> Bool {
        guard distance < Self.protectRadius else { return false }
        return try services.canSee(point, from: centre, ignoringPortals: false)
    }

    /// Counts a defence for a player and shows its award.
    ///
    /// - Parameter client: The player.
    private mutating func defend(_ client: Int) {
        clients[client].playerState[.defendCount] &+= 1
        award(.defendAward, to: client)
    }

    /// Notes when an attacker hurts an enemy carrying a flag or cubes, for the danger bonus
    /// (`Team_CheckHurtCarrier`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - target: The entity hurt.
    ///   - attacker: The entity that hurt it.
    mutating func noteHurtCarrier(target: Int, attacker: Int) {
        guard let victim = entities[target].client, let hurter = entities[attacker].client else { return }
        let team = clients[victim].session.team
        let flag = Int((team == Team.red.rawValue ? Powerup.blueFlag : .redFlag).rawValue)
        let isEnemy = team != clients[hurter].session.team
        if clients[victim].playerState.powerups[flag] != 0 && isEnemy
            || clients[victim].playerState.generic1 != 0 && isEnemy
        {
            clients[hurter].persistent.teamState.lastCarrierHurtTime = Float(level.time)
        }
    }

    /// Plays the "almost" announcement to a carrier killed within 200 units of where it would have scored, and
    /// to its killer (`CheckAlmostCapture` and `CheckAlmostScored`, `g_combat.c`).
    ///
    /// - Parameters:
    ///   - number: The player that died.
    ///   - attacker: The entity that killed it.
    mutating func checkAlmostScored(_ number: Int, attacker: Int) {
        guard let client = entities[number].client else { return }
        let player = clients[client].playerState
        let isBlue = clients[client].session.team == Team.blue.rawValue
        let flags = [Powerup.redFlag, .blueFlag, .neutralFlag].map { Int($0.rawValue) }
        if flags.contains(where: { player.powerups[$0] != 0 }) {
            let isCapture = variable(.gameType).integer == GameType.captureTheFlag.rawValue
            let name = isCapture == isBlue ? "team_CTF_blueflag" : "team_CTF_redflag"
            var goal = find(name, after: nil, in: \.classname)
            while let flag = goal, entities[flag].flags & Self.droppedItemFlag != 0 {
                goal = find(name, after: flag, in: \.classname)
            }
            if let goal, !entities[goal].shared.serverFlags.contains(.noClient) {
                almostScored(number, attacker: attacker, near: entities[goal].state.origin)
            }
        }
        if player.generic1 != 0,
            let obelisk = find(isBlue ? "team_redobelisk" : "team_blueobelisk", after: nil, in: \.classname)
        {
            almostScored(number, attacker: attacker, near: entities[obelisk].state.origin)
        }
    }

    /// Turns over the "almost" event bit for a player within 200 units of a goal, and for its killer.
    ///
    /// - Parameters:
    ///   - number: The player that died.
    ///   - attacker: The entity that killed it.
    ///   - goal: Where it would have scored.
    private mutating func almostScored(_ number: Int, attacker: Int, near goal: Vector3) {
        guard let client = entities[number].client, (clients[client].playerState.origin - goal).length < 200
        else { return }
        clients[client].playerState[.playerEvents] ^= Self.almostScoredEvent
        if let killer = entities[attacker].client {
            clients[killer].playerState[.playerEvents] ^= Self.almostScoredEvent
        }
    }
}
