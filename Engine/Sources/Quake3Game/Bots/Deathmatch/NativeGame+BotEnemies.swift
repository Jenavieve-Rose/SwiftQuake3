// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotFindEnemy`, `BotTeamFlagCarrierVisible`, `BotTeamFlagCarrier`,
// `BotEnemyFlagCarrierVisible`, `BotVisibleTeamMatesAndEnemies`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: enemies and flag carriers

extension NativeGame {
    /// Looks for a new enemy for a bot, and makes it the bot's enemy (`BotFindEnemy`).
    ///
    /// A bot keeps an enemy that carries a flag. Otherwise it looks at every other client in order and takes the
    /// first that is alive, visible to it and not a teammate, skipping invisible players that don't shoot, chatting
    /// players (unless it is an easy fragger), players just out of a teleporter, players farther than the current
    /// enemy (unless they carry a flag) and players beyond its alertness's range. A bot that was hurt, or sees the
    /// player shoot, looks all around; otherwise its field of vision narrows with distance. A distant player that
    /// doesn't see the bot is left alone when the bot would rather retreat.
    ///
    /// ```swift
    /// if try findEnemy(client, current: -1) { try enter(.battleFight, of: client, reason: "seek ltg: found enemy") }
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - current: The bot's current enemy, or -1 for none.
    /// - Returns: `true` if the bot has a new enemy; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func findEnemy(_ client: Int, current: Int) throws(EngineError) -> Bool {
        let character = bots.states[client].character
        let alertness = try boundedCharacteristicFloat(character, .alertness, minimum: 0, maximum: 1)
        let easyFragger = try boundedCharacteristicFloat(character, .easyFragger, minimum: 0, maximum: 1)
        let health = bots.states[client].inventory[BotInventory.health]
        let wasHurt = bots.states[client].lastHealth > health
        bots.states[client].lastHealth = health
        var currentDistance: Float = 0
        if current >= 0 {
            let information = try botEntityInformation(current)
            if try entityCarriesFlag(information) { return false }
            let direction = information.origin - bots.states[client].origin
            currentDistance = direction.dot(direction)
        }
        let range = 900 + alertness * 4000
        for other in 0..<botClientSearchLimit() where other != client && other != current {
            let information = try botEntityInformation(other)
            guard information.isValid else { continue }
            if try isEntityDead(information) || Int(information.number) == bots.states[client].entity { continue }
            let isShooting = try isEntityShooting(information)
            if try isEntityInvisible(information), !isShooting { continue }
            if easyFragger < 0.5, try isEntityChatting(information) { continue }
            if bots.lastTeleportTime > bots.floatTime - 3 {
                let fromTeleport = information.origin - bots.lastTeleportOrigin
                if fromTeleport.dot(fromTeleport) < 70 * 70 { continue }
            }
            let direction = information.origin - bots.states[client].origin
            let distance = direction.dot(direction)
            if try !entityCarriesFlag(information), current >= 0, distance > currentDistance { continue }
            if distance > range * range { continue }
            if try isSameTeam(client, entity: other) { continue }
            let fieldOfView: Float =
                current < 0 && (wasHurt || isShooting) ? 360 : 180 - (90 - min(distance, 810 * 810) / (810 * 9))
            let state = bots.states[client]
            let visibility = try entityVisibility(
                viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, fieldOfView: fieldOfView,
                entity: other)
            if visibility <= 0 { continue }
            if current < 0, distance > 100 * 100, !wasHurt, !isShooting {
                let angles = GameMath.angles(of: bots.states[client].origin - information.origin)
                if try !Self.isInFieldOfVision(viewAngles: information.angles, fieldOfView: 90, angles: angles) {
                    try updateBattleInventory(client, enemy: other)
                    if try wantsToRetreat(client) { continue }
                }
            }
            bots.states[client].enemy = Int(information.number)
            bots.states[client].timers.enemySight = current >= 0 ? bots.floatTime - 2 : bots.floatTime
            bots.states[client].isEnemySuicide = false
            bots.states[client].timers.enemyDeath = 0
            bots.states[client].timers.enemyVisible = bots.floatTime
            return true
        }
        return false
    }

    /// Returns the first visible teammate of a bot who carries a flag (`BotTeamFlagCarrierVisible`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The teammate's client number, or -1 for none.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func teamFlagCarrierVisible(_ client: Int) throws(EngineError) -> Int {
        try firstFlagCarrier(of: client, onSameTeam: true, mustBeVisible: true)
    }

    /// Returns the first teammate of a bot who carries a flag, seen or not (`BotTeamFlagCarrier`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The teammate's client number, or -1 for none.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func teamFlagCarrier(_ client: Int) throws(EngineError) -> Int {
        try firstFlagCarrier(of: client, onSameTeam: true, mustBeVisible: false)
    }

    /// Returns the first visible enemy of a bot who carries a flag (`BotEnemyFlagCarrierVisible`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The enemy's client number, or -1 for none.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func enemyFlagCarrierVisible(_ client: Int) throws(EngineError) -> Int {
        try firstFlagCarrier(of: client, onSameTeam: false, mustBeVisible: true)
    }

    /// Counts the visible teammates and enemies of a bot within a range (`BotVisibleTeamMatesAndEnemies`).
    ///
    /// As in id, only players who carry a flag are counted.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - range: The farthest distance that counts, in units.
    /// - Returns: How many teammates and how many enemies the bot sees.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func visibleTeammatesAndEnemies(_ client: Int, range: Float) throws(EngineError) -> (
        teammates: Int32, enemies: Int32
    ) {
        var counts: (teammates: Int32, enemies: Int32) = (0, 0)
        for other in 0..<botClientSearchLimit() where other != client {
            let information = try botEntityInformation(other)
            guard information.isValid, try entityCarriesFlag(information) else { continue }
            let direction = information.origin - bots.states[client].origin
            if direction.dot(direction) > range * range { continue }
            guard try isVisibleToBot(client, other) else { continue }
            if try isSameTeam(client, entity: other) {
                counts.teammates += 1
            } else {
                counts.enemies += 1
            }
        }
        return counts
    }

    /// Returns the first other client carrying a flag, on the bot's team or not, and seen by the bot or not.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - onSameTeam: Whether the carrier must be a teammate, or must not be.
    ///   - mustBeVisible: Whether the bot must see the carrier, all around.
    /// - Returns: The carrier's client number, or -1 for none.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func firstFlagCarrier(of client: Int, onSameTeam: Bool, mustBeVisible: Bool)
        throws(EngineError) -> Int
    {
        for other in 0..<botClientSearchLimit() where other != client {
            let information = try botEntityInformation(other)
            guard information.isValid, try entityCarriesFlag(information) else { continue }
            guard try isSameTeam(client, entity: other) == onSameTeam else { continue }
            if mustBeVisible, try !isVisibleToBot(client, other) { continue }
            return other
        }
        return -1
    }

    /// Returns `true` if a bot sees a client, looking all around; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - other: The client to look for.
    /// - Returns: `true` when ``entityVisibility(viewer:eye:viewAngles:fieldOfView:entity:)`` is above 0;
    ///   otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func isVisibleToBot(_ client: Int, _ other: Int) throws(EngineError) -> Bool {
        let state = bots.states[client]
        let visibility = try entityVisibility(
            viewer: state.entity, eye: state.eye, viewAngles: state.viewAngles, fieldOfView: 360, entity: other)
        return visibility > 0
    }

    /// Returns how many client numbers the bot AI's loops over players look at: `maxclients`, at most `MAX_CLIENTS`.
    ///
    /// - Returns: The number of clients to search.
    func botClientSearchLimit() -> Int {
        max(0, min(Int(bots.maximumClients), Self.clientLimit))
    }
}
