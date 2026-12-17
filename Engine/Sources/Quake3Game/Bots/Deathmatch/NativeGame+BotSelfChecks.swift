// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotSetTeleportTime`, `BotIsDead`, `BotIsObserver`, `BotIntermission`,
// `BotInLavaOrSlime`, `BotMapScripts`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

// MARK: - 14.9b: the bot's own state

extension NativeGame {
    /// The box below which the crusher of `q3tourney6` kills, in world units.
    static let tourney6CrusherBounds = (minimum: Vector3(700, 204, 672), maximum: Vector3(964, 468, 680))

    /// The button that starts the crusher of `q3tourney6`.
    static let tourney6CrusherButton = Vector3(304, 352, 920)

    /// Notes the time when a bot's teleport flag toggles, which it does at every teleport (`BotSetTeleportTime`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func setTeleportTime(_ client: Int) throws(EngineError) {
        let flags = bots.states[client].currentPlayerState.entityFlags
        if (flags ^ bots.states[client].lastEntityFlags) & EntityFlags.teleported.rawValue != 0 {
            bots.states[client].timers.teleport = bots.floatTime
        }
        bots.states[client].lastEntityFlags = flags
    }

    /// Returns `true` if a bot is dead; otherwise, `false` (`BotIsDead`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when its movement type is dead; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isBotDead(_ client: Int) throws(EngineError) -> Bool {
        bots.states[client].currentPlayerState.movementType == MovementType.dead.rawValue
    }

    /// Returns `true` if a bot spectates; otherwise, `false` (`BotIsObserver`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when it moves as a spectator or its configuration string puts it on the spectators' team;
    ///   otherwise, `false`.
    /// - Throws: `EngineError` when the engine fails.
    func isBotObserver(_ client: Int) throws(EngineError) -> Bool {
        if bots.states[client].currentPlayerState.movementType == MovementType.spectator.rawValue { return true }
        let team = QVMLibrary.integer(from: Self.value(of: "t", in: try botPlayerInformation(client)))
        return team == Team.spectator.rawValue
    }

    /// Returns `true` if the level is at its intermission or the bot is frozen; otherwise, `false`
    /// (`BotIntermission`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when the level's intermission has started or the bot's movement type is freeze or
    ///   intermission; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isAtIntermission(_ client: Int) throws(EngineError) -> Bool {
        if level.intermissionTime != 0 { return true }
        let type = bots.states[client].currentPlayerState.movementType
        return type == MovementType.freeze.rawValue || type == MovementType.intermission.rawValue
    }

    /// Returns `true` if a bot's feet are in lava or slime; otherwise, `false` (`BotInLavaOrSlime`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` when the library's contents 23 units below the bot's origin hold lava or slime; otherwise,
    ///   `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func isInLavaOrSlime(_ client: Int) throws(EngineError) -> Bool {
        var feet = bots.states[client].origin
        feet.z -= 23
        let contents = try navigationPointContents(feet)
        return contents & Int32(bitPattern: ContentFlags.lava.union(.slime).rawValue) != 0
    }

    /// Runs id's map-specific bot behaviour (`BotMapScripts`).
    ///
    /// On `q3tourney6` and `mpq3tourney6` bots never ride the `func_bobbing`. On `q3tourney6` a bot that isn't
    /// itself under the crusher shoots the crusher's button when an enemy, and no teammate, is under it: it aims at
    /// the button with an error that shrinks with its aim accuracy, and fires once the button is within 20 degrees
    /// of its view.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func mapScripts(_ client: Int) throws(EngineError) {
        let mapName = Self.value(of: "mapname", in: services.serverInformation())
        let notBobbing = ~AASRouteFlags.functionBob.rawValue
        if mapName.gameBytes.prefix(127).elementsEqual("mpq3tourney6".gameBytes, by: Self.sameIgnoringCase) {
            bots.states[client].travelFlags &= notBobbing
            return
        }
        guard mapName.gameBytes.prefix(127).elementsEqual("q3tourney6".gameBytes, by: Self.sameIgnoringCase) else {
            return
        }
        bots.states[client].travelFlags &= notBobbing
        let bounds = Self.tourney6CrusherBounds
        if Self.isUnderCrusher(bots.states[client].origin, bounds) { return }
        guard try isEnemyUnderCrusher(client, bounds) else { return }
        bots.states[client].flags.insert(.idealViewSet)
        var ideal = GameMath.angles(of: Self.tourney6CrusherButton - bots.states[client].eye)
        let accuracy = try boundedCharacteristicFloat(
            bots.states[client].character, .aimAccuracy, minimum: 0, maximum: 1)
        ideal.x += 8 * random.signedFraction() * (1 - accuracy)
        ideal.x = GameMath.normalized360(ideal.x)
        ideal.y += 8 * random.signedFraction() * (1 - accuracy)
        ideal.y = GameMath.normalized360(ideal.y)
        bots.states[client].idealViewAngles = ideal
        let isAimed = try Self.isInFieldOfVision(
            viewAngles: bots.states[client].viewAngles, fieldOfView: 20, angles: ideal)
        // id's InFieldOfVision steps the ideal pitch and yaw it is given once more.
        bots.states[client].idealViewAngles.x = GameMath.normalized360(ideal.x)
        bots.states[client].idealViewAngles.y = GameMath.normalized360(ideal.y)
        if isAimed { try botAttack(client) }
    }

    /// Returns `true` if an enemy, and no teammate met before one, stands under the crusher of `q3tourney6`;
    /// otherwise, `false`.
    ///
    /// id's loop stops at the first teammate under the crusher, so an enemy met earlier no longer counts.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - bounds: The crusher's box.
    /// - Returns: `true` when the bot should shoot the button; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func isEnemyUnderCrusher(
        _ client: Int, _ bounds: (minimum: Vector3, maximum: Vector3)
    ) throws(EngineError) -> Bool {
        var shoot = false
        for other in 0..<max(0, min(Int(bots.maximumClients), Self.clientLimit)) where other != client {
            let information = try botEntityInformation(other)
            guard information.isValid else { continue }
            if try isEntityDead(information) || Int(information.number) == bots.states[client].entity { continue }
            guard Self.isUnderCrusher(information.origin, bounds) else { continue }
            if try isSameTeam(client, entity: other) { return false }
            shoot = true
        }
        return shoot
    }

    /// Returns `true` if a point is inside the crusher's box across and below its bottom; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - bounds: The crusher's box.
    /// - Returns: `true` when the point is strictly inside the box's x and y range and below its minimum z;
    ///   otherwise, `false`.
    private static func isUnderCrusher(_ point: Vector3, _ bounds: (minimum: Vector3, maximum: Vector3)) -> Bool {
        point.x > bounds.minimum.x && point.x < bounds.maximum.x && point.y > bounds.minimum.y
            && point.y < bounds.maximum.y && point.z < bounds.minimum.z
    }

    /// Returns `true` if two bytes are equal once ASCII letters are lower case, as `Q_stricmp` compares; otherwise,
    /// `false`.
    ///
    /// - Parameters:
    ///   - first: One byte.
    ///   - second: The other.
    /// - Returns: `true` when they match; otherwise, `false`.
    private static func sameIgnoringCase(_ first: UInt8, _ second: UInt8) -> Bool {
        first.lowercasedASCII == second.lowercasedASCII
    }
}
