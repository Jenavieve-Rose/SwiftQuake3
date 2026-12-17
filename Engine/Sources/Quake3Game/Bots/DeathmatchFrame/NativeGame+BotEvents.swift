// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotCheckForGrenades`, `BotCheckEvents`, `BotCheckSnapshot`, `BotCheckAir`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The bot inventory slots this file reads (`INVENTORY_*`, `inv.h`).
    private enum EventInventory {
        /// The personal teleporter (`INVENTORY_TELEPORTER`).
        static let teleporter = 30

        /// The battle suit (`INVENTORY_ENVIRONMENTSUIT`).
        static let environmentSuit = 36
    }

    /// The most sounds a level registers (`MAX_SOUNDS`, `q_shared.h`).
    private static let soundLimit: Int32 = 256

    /// Makes a bot avoid a grenade lying near it (`BotCheckForGrenades`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - state: An entity the bot sees.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func checkForGrenades(_ client: Int, state: EntityState) throws(EngineError) {
        guard state.entityType == EntityType.missile.rawValue, state.weapon == Weapon.grenadeLauncher.rawValue else {
            return
        }
        try addBotAvoidSpot(bots.states[client].moveState, origin: state.position.base, radius: 160, kind: .always)
    }

    /// Reacts to the event an entity carries, once for each new event (`BotCheckEvents`).
    ///
    /// Obituaries count the bot's deaths and kills; in capture the flag, team sounds track the flags; a powerup
    /// respawning sends the bot for it; a teleport marks where a player arrived; and a bot falling into a pit
    /// uses its personal teleporter.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - state: An entity the bot sees, or the bot itself with its player state's event.
    /// - Throws: `EngineError` when the engine or the bot library fails.
    mutating func checkEvents(_ client: Int, state: EntityState) throws(EngineError) {
        let number = Int(state.number)
        // id reads the game entity directly: there is no other fast way.
        if bots.states[client].entityEventTimes[number] == entities[number].eventTime { return }
        bots.states[client].entityEventTimes[number] = entities[number].eventTime
        let events = EntityType.events.rawValue
        let raw = state.entityType > events ? state.entityType - events : state.event
        switch EntityEvent(rawValue: raw & ~EntityEvent.sequenceBits) {
        case .obituary: countObituary(client, state: state)
        case .globalSound:
            guard let sound = try eventSound(state, name: "EV_GLOBAL_SOUND") else { return }
            // A powerup respawned: go and get it.
            if sound == "sound/items/poweruprespawn.wav" { try goForPowerups(client) }
        case .globalTeamSound: trackFlags(client, sound: state.eventParameter)
        case .teleportIn:
            bots.lastTeleportOrigin = state.origin
            bots.lastTeleportTime = bots.floatTime
        case .generalSound:
            // Only a sound played on the bot itself.
            guard state.number == bots.states[client].client,
                let sound = try eventSound(state, name: "EV_GENERAL_SOUND")
            else { return }
            // Falling into a death pit: use the personal teleporter.
            if sound == "*falling1.wav", bots.states[client].inventory[EventInventory.teleporter] > 0 {
                try botUse(bots.states[client].client)
            }
        default:
            // id meant footsteps, weapon fire and the like to become noises a bot hears, but never did.
            break
        }
    }

    /// Counts an obituary in a bot's deaths, kills or its enemy's suicides, as `BotCheckEvents` does.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - state: The obituary: the target, the attacker and the means of death.
    private mutating func countObituary(_ client: Int, state: EntityState) {
        let target = state.otherEntity
        let attacker = state.otherEntity2
        let meansOfDeath = state.eventParameter
        let bot = bots.states[client]
        if target == bot.client {
            bots.states[client].deathType = meansOfDeath
            bots.states[client].lastKilledBy = Int(attacker)
            bots.states[client].isSuicide =
                target == attacker || target == GameRules.noEntity || target == GameRules.worldEntity
            bots.states[client].deaths += 1
        } else if attacker == bot.client {
            // The bot killed this client.
            bots.states[client].enemyDeathType = meansOfDeath
            bots.states[client].lastKilledPlayer = Int(target)
            bots.states[client].timers.killedEnemy = bots.floatTime
            bots.states[client].kills += 1
        } else if attacker == Int32(bot.enemy) && target == attacker {
            bots.states[client].isEnemySuicide = true
        }
    }

    /// Returns the sound an event plays, or `nil` when its index is out of range, which id reports.
    ///
    /// - Parameters:
    ///   - state: The event's entity, whose parameter is the sound's index.
    ///   - name: The event's name in id's report.
    /// - Returns: The sound's path, cut to id's 128-byte buffer, or `nil`.
    /// - Throws: `EngineError` when the engine fails.
    private func eventSound(_ state: EntityState, name: String) throws(EngineError) -> String? {
        let index = state.eventParameter
        if index < 0 || index > Self.soundLimit {
            try botPrint(.error, "\(name): eventParm (%d) out of range\n", .integer(index))
            return nil
        }
        let sound = try services.configurationString(at: GameConfigurationStrings.sounds + Int(index))
        return Self.cutToBuffer(sound, capacity: 128)
    }

    /// Tracks the flags from a capture-the-flag team sound, as `BotCheckEvents` does.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - sound: The `GTS_*` sound.
    private mutating func trackFlags(_ client: Int, sound: Int32) {
        guard bots.gameType == GameType.captureTheFlag.rawValue else { return }
        switch TeamSound(rawValue: sound) {
        case .redCapture, .blueCapture:
            bots.states[client].team.blueFlagStatus = 0
            bots.states[client].team.redFlagStatus = 0
        case .redReturn:
            // The blue flag returned.
            bots.states[client].team.blueFlagStatus = 0
        case .blueReturn:
            // The red flag returned.
            bots.states[client].team.redFlagStatus = 0
        case .redTaken:
            // The blue flag was taken.
            bots.states[client].team.blueFlagStatus = 1
        case .blueTaken:
            // The red flag was taken.
            bots.states[client].team.redFlagStatus = 1
        default:
            return
        }
        bots.states[client].team.hasFlagStatusChanged = true
    }

    /// Goes through the entities in a bot's snapshot for events and grenades, then its own player state's
    /// event (`BotCheckSnapshot`).
    ///
    /// The bot's avoid spots, kamikaze body and proximity mines are cleared first.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the engine or the bot library fails.
    mutating func checkSnapshot(_ client: Int) throws(EngineError) {
        try addBotAvoidSpot(bots.states[client].moveState, origin: .zero, radius: 0, kind: .clear)
        bots.states[client].kamikazeBody = 0
        bots.states[client].proximityMines = []
        let number = bots.states[client].client
        var sequence = 0
        while let entry = botSnapshotEntityState(of: number, at: sequence) {
            sequence = entry.next
            // id's state is cleared when the entity can't be seen.
            let state = entry.state ?? EntityState()
            try checkEvents(client, state: state)
            try checkForGrenades(client, state: state)
        }
        var own = botVisibleEntityState(number) ?? EntityState()
        own.event = bots.states[client].currentPlayerState.externalEvent
        own.eventParameter = bots.states[client].currentPlayerState.externalEventParameter
        try checkEvents(client, state: own)
    }

    /// Notes the time a bot last had air, unless it is in liquid without a battle suit (`BotCheckAir`).
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func checkAir(_ client: Int) throws(EngineError) {
        if bots.states[client].inventory[EventInventory.environmentSuit] <= 0 {
            let liquid = Int32(bitPattern: ContentFlags([.water, .slime, .lava]).rawValue)
            if try navigationPointContents(bots.states[client].eye) & liquid != 0 { return }
        }
        bots.states[client].timers.lastAir = bots.floatTime
    }
}
