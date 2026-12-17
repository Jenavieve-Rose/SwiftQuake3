// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`EntityIsDead`, `EntityCarriesFlag`, `EntityIsInvisible`, `EntityIsShooting`,
// `EntityIsChatting`, `EntityHasQuad`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

// MARK: - 14.9b: what the library knows of an entity

extension NativeGame {
    /// Returns `true` if an entity is a player who isn't moving normally, such as a dead or spectating one;
    /// otherwise, `false` (`EntityIsDead`).
    ///
    /// id reads the player's state into an uninitialised local, so for a client that isn't in use its answer is
    /// whatever the stack held; the port says `false` then (`Reference/DIFFERENCES.md`). Callers only ask about
    /// valid entities, which are in use.
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` for a client number whose player state's movement type isn't normal; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isEntityDead(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        guard (0..<Int32(Self.clientLimit)).contains(entity.number),
            let state = botClientState(Int(entity.number))
        else { return false }
        return state.movementType != MovementType.normal.rawValue
    }

    /// Returns `true` if an entity carries the red or blue flag; otherwise, `false` (`EntityCarriesFlag`).
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` when its powerups include either flag; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func entityCarriesFlag(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        Self.hasPowerup(.redFlag, entity) || Self.hasPowerup(.blueFlag, entity)
    }

    /// Returns `true` if an entity is invisible and carries no flag; otherwise, `false` (`EntityIsInvisible`).
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` when it has invisibility and no flag, which always shows; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isEntityInvisible(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        if try entityCarriesFlag(entity) { return false }
        return Self.hasPowerup(.invisibility, entity)
    }

    /// Returns `true` if an entity is firing; otherwise, `false` (`EntityIsShooting`).
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` when its flags include `EF_FIRING`; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isEntityShooting(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        entity.flags & EntityFlags.firing.rawValue != 0
    }

    /// Returns `true` if an entity is typing; otherwise, `false` (`EntityIsChatting`).
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` when its flags include `EF_TALK`; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isEntityChatting(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        entity.flags & EntityFlags.talking.rawValue != 0
    }

    /// Returns `true` if an entity has quad damage; otherwise, `false` (`EntityHasQuad`).
    ///
    /// - Parameter entity: What the library knows of the entity.
    /// - Returns: `true` when its powerups include quad damage; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func entityHasQuad(_ entity: AASEntityInfo) throws(EngineError) -> Bool {
        Self.hasPowerup(.quad, entity)
    }

    /// Returns `true` if an entity's powerup bits include a powerup; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - powerup: The powerup, whose raw value is its bit.
    ///   - entity: What the library knows of the entity.
    /// - Returns: `true` when the bit is set; otherwise, `false`.
    private static func hasPowerup(_ powerup: Powerup, _ entity: AASEntityInfo) -> Bool {
        entity.powerups & (1 << Int32(powerup.rawValue)) != 0
    }
}
