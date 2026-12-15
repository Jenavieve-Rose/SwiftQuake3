// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The flag of an item a player dropped, which goes when picked up (`FL_DROPPED_ITEM`, `g_local.h`).
    static let droppedItemFlag: Int32 = 0x1000

    /// The bit of `PERS_PLAYEREVENTS` that a powerup taken from in front of a player turns over for that player
    /// (`PLAYEREVENT_DENIEDREWARD`, `bg_public.h`).
    static let deniedRewardEvent: Int32 = 0x1

    /// The seconds before armour, health, ammunition, a holdable item, mega health and a powerup come back
    /// (`RESPAWN_*`, `g_items.c`).
    static let respawnSeconds:
        (armour: Int32, health: Int32, ammunition: Int32, holdable: Int32, megaHealth: Int32, powerup: Int32) =
            (25, 35, 40, 60, 35, 120)

    /// Lets a living player pick up an item it touches, then hides the item until it comes back (`Touch_Item`,
    /// `g_items.c`).
    ///
    /// A dropped item goes for good once its event has gone out; an item with a `wait` of -1 never comes back.
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - other: The entity touching it.
    /// - Throws: `EngineError` when the log, a target, a temporary entity or a flag's rules fail.
    mutating func touchItem(_ number: Int, by other: Int) throws(EngineError) {
        let gameType = variable(.gameType).integer
        guard let client = entities[other].client, entities[other].health >= 1, let index = entities[number].item,
            GameItem.canBeGrabbed(entities[number].state, by: clients[client].playerState, in: gameType)
        else { return }
        let item = GameItem.all[index]
        try logPrint("Item: %i %s\n", .integer(Int32(other)), .string(item.className ?? ""))
        var predicts = clients[client].persistent.predictsItemPickup
        var respawn: Int32
        switch item.kind {
        case .weapon: respawn = pickUpWeapon(number, by: client)
        case .ammunition: respawn = pickUpAmmunition(number, by: client)
        case .armour: respawn = pickUpArmour(number, by: client)
        case .health: respawn = pickUpHealth(number, by: other)
        case .powerup:
            respawn = try pickUpPowerup(number, by: client)
            predicts = false
        case .team: respawn = try pickUpTeamItem(number, by: other)
        case .holdable: respawn = pickUpHoldable(number, by: client)
        default: return
        }
        guard respawn != 0 else { return }
        let model = entities[number].state.modelIndex
        if predicts {
            addPredictableEvent(.itemPickup, parameter: model, to: other)
        } else {
            addEvent(EntityEvent.itemPickup.rawValue, parameter: model, to: other)
        }
        if item.kind == .powerup || item.kind == .team {
            let pickup = try spawnTemporaryEntity(at: entities[number].state.position.base, event: .globalItemPickup)
            entities[pickup].state.eventParameter = model
            if entities[number].speed == 0 {
                entities[pickup].shared.serverFlags.insert(.broadcast)
            } else {
                entities[pickup].shared.serverFlags.insert(.singleClient)
                entities[pickup].shared.singleClient = Int32(other)
            }
        }
        try useTargets(of: number, activator: other)
        try hide(number, respawningAfter: respawn)
    }

    /// Hides an item that was picked up, and sets when it comes back.
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - seconds: The seconds the pickup gave; the item's own `wait` and `random` change it.
    /// - Throws: `EngineError` when the item can't be linked.
    private mutating func hide(_ number: Int, respawningAfter seconds: Int32) throws(EngineError) {
        entities[number].shared.serverFlags.insert(.noClient)
        entities[number].state.entityFlags |= EntityFlags.hidden.rawValue
        entities[number].shared.contents = 0
        if entities[number].wait == -1 {
            entities[number].unlinkAfterEvent = true
            return
        }
        var respawn = seconds
        if entities[number].wait != 0 { respawn = Int32(truncating: entities[number].wait) }
        if entities[number].random != 0 {
            respawn = Int32(truncating: Float(respawn) + random.signedFraction() * entities[number].random)
            respawn = max(respawn, 1)
        }
        if entities[number].flags & Self.droppedItemFlag != 0 { entities[number].freeAfterEvent = true }
        if respawn <= 0 {
            entities[number].nextThink = 0
            entities[number].think = nil
        } else {
            entities[number].nextThink = level.time &+ respawn &* 1000
            entities[number].think = .respawnItem
        }
        try services.link(handle(of: number), in: &self)
    }

    /// Returns the item's count if it has one, otherwise its kind's quantity.
    ///
    /// - Parameter number: The item.
    /// - Returns: How much it gives.
    private func quantity(of number: Int) -> Int32 {
        if entities[number].count != 0 { return entities[number].count }
        return entities[number].item.map { GameItem.all[$0].quantity } ?? 0
    }

    /// Adds ammunition to a player's, up to 200 (`Add_Ammo`, `g_items.c`).
    ///
    /// - Parameters:
    ///   - client: The player's client.
    ///   - weapon: The weapon's number.
    ///   - count: The rounds.
    mutating func addAmmunition(to client: Int, weapon: Int32, count: Int32) {
        let slot = Int(weapon)
        clients[client].playerState.ammunition[slot] = min(clients[client].playerState.ammunition[slot] &+ count, 200)
    }

    /// Gives a player a weapon and its ammunition (`Pickup_Weapon`, `g_items.c`).
    ///
    /// Outside team games a weapon on the map gives only what the player lacks of its quantity, and at least one
    /// round. A count below 0 gives none.
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - client: The player's client.
    /// - Returns: The seconds until it comes back: `g_weaponrespawn`, or `g_weaponTeamRespawn` in team games.
    private mutating func pickUpWeapon(_ number: Int, by client: Int) -> Int32 {
        let weapon = entities[number].item.map { GameItem.all[$0].tag } ?? 0
        let isTeam = variable(.gameType).integer == GameType.team.rawValue
        var amount: Int32 = 0
        if entities[number].count >= 0 {
            amount = quantity(of: number)
            if entities[number].flags & Self.droppedItemFlag == 0 && !isTeam {
                let held = clients[client].playerState.ammunition[Int(weapon)]
                amount = held < amount ? amount &- held : 1
            }
        }
        clients[client].playerState[.weapons] |= 1 << weapon
        addAmmunition(to: client, weapon: weapon, count: amount)
        if weapon == Weapon.grapplingHook.rawValue { clients[client].playerState.ammunition[Int(weapon)] = -1 }
        return variable(isTeam ? .weaponTeamRespawn : .weaponRespawn).integer
    }

    /// Gives a player ammunition (`Pickup_Ammo`, `g_items.c`).
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - client: The player's client.
    /// - Returns: The seconds until it comes back.
    private mutating func pickUpAmmunition(_ number: Int, by client: Int) -> Int32 {
        let weapon = entities[number].item.map { GameItem.all[$0].tag } ?? 0
        addAmmunition(to: client, weapon: weapon, count: quantity(of: number))
        return Self.respawnSeconds.ammunition
    }

    /// Gives a player armour, up to twice its maximum health (`Pickup_Armor`, `g_items.c`).
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - client: The player's client.
    /// - Returns: The seconds until it comes back.
    private mutating func pickUpArmour(_ number: Int, by client: Int) -> Int32 {
        let added = entities[number].item.map { GameItem.all[$0].quantity } ?? 0
        let limit = clients[client].playerState[.maximumHealth] &* 2
        clients[client].playerState[.armour] = min(clients[client].playerState[.armour] &+ added, limit)
        return Self.respawnSeconds.armour
    }

    /// Gives a player health: up to its maximum, or twice it for the small and mega health (`Pickup_Health`,
    /// `g_items.c`).
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - other: The player's entity.
    /// - Returns: The seconds until it comes back.
    private mutating func pickUpHealth(_ number: Int, by other: Int) -> Int32 {
        guard let client = entities[other].client else { return 0 }
        let itemQuantity = entities[number].item.map { GameItem.all[$0].quantity } ?? 0
        let maximum = clients[client].playerState[.maximumHealth]
        let limit = itemQuantity != 5 && itemQuantity != 100 ? maximum : maximum &* 2
        entities[other].health = min(entities[other].health &+ quantity(of: number), limit)
        clients[client].playerState[.health] = entities[other].health
        return itemQuantity == 100 ? Self.respawnSeconds.megaHealth : Self.respawnSeconds.health
    }

    /// Gives a player a holdable item (`Pickup_Holdable`, `g_items.c`).
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - client: The player's client.
    /// - Returns: The seconds until it comes back.
    private mutating func pickUpHoldable(_ number: Int, by client: Int) -> Int32 {
        guard let index = entities[number].item else { return 0 }
        clients[client].playerState[.holdableItem] = Int32(index)
        if GameItem.all[index].tag == HoldableItem.kamikaze.rawValue {
            clients[client].playerState.entityFlags |= EntityFlags.kamikaze.rawValue
        }
        return Self.respawnSeconds.holdable
    }

    /// Gives a player a powerup's seconds, and a "denied" to each other player who was looking at it close by
    /// (`Pickup_Powerup`, `g_items.c`).
    ///
    /// A powerup the player didn't have starts at the last whole second.
    ///
    /// - Parameters:
    ///   - number: The item.
    ///   - client: The player's client.
    /// - Returns: The seconds until it comes back.
    /// - Throws: `EngineError` when a trace fails.
    private mutating func pickUpPowerup(_ number: Int, by client: Int) throws(EngineError) -> Int32 {
        let slot = Int(entities[number].item.map { GameItem.all[$0].tag } ?? 0)
        if clients[client].playerState.powerups[slot] == 0 {
            clients[client].playerState.powerups[slot] = level.time &- level.time % 1000
        }
        clients[client].playerState.powerups[slot] &+= quantity(of: number) &* 1000
        let base = entities[number].state.position.base
        for other in 0..<level.maximumClients where other != client {
            let player = clients[other].playerState
            guard clients[other].persistent.connection != .disconnected, player[.health] > 0 else { continue }
            if variable(.gameType).integer >= GameType.team.rawValue
                && clients[client].session.team == clients[other].session.team
            {
                continue
            }
            var delta = base - player.origin
            guard delta.normalize() <= 192 else { continue }
            guard delta.dot(GameMath.directions(of: player.viewAngles).forward) >= 0.4 else { continue }
            let query = TraceQuery(
                start: player.origin, end: base, box: Bounds(minimum: .zero, maximum: .zero), mask: .solid)
            guard try services.trace(query, passing: GameRules.noEntity, in: &self).result.fraction == 1 else {
                continue
            }
            clients[other].playerState[.playerEvents] ^= Self.deniedRewardEvent
        }
        return Self.respawnSeconds.powerup
    }
}
