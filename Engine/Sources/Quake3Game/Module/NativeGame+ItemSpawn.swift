// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Half the size of an item's box (`ITEM_RADIUS`, `bg_public.h`).
    static let itemRadius: Float = 15

    /// Sets up an item the map places: it drops to the floor two frames later, once what it might stand on has
    /// spawned (`G_SpawnItem`, `g_items.c`).
    ///
    /// An item that `disable_<classname>` turns off is registered but never placed.
    ///
    /// - Parameters:
    ///   - number: The item's entity.
    ///   - index: The item's place in ``GameItem/all``.
    /// - Throws: `EngineError` when a sound can't be added.
    mutating func spawnItem(_ number: Int, item index: Int) throws(EngineError) {
        entities[number].random = spawnFloat("random", default: "0")
        entities[number].wait = spawnFloat("wait", default: "0")
        registeredItems[index] = true
        let item = GameItem.all[index]
        guard services.variableInteger("disable_\(item.className ?? "")") == 0 else { return }
        entities[number].item = index
        entities[number].nextThink = level.time &+ Self.frameTime &* 2
        entities[number].think = .finishSpawningItem
        entities[number].physicsBounce = 0.5
        if item.kind == .powerup {
            _ = try soundIndex("sound/items/poweruprespawn.wav")
            entities[number].speed = spawnFloat("noglobalsound", default: "0")
        }
    }

    /// Gives an item its box and touch, then drops it to the floor below it, or leaves it hanging when its first
    /// spawn flag is set (`FinishSpawningItem`, `g_items.c`).
    ///
    /// An item that is a team's slave or is named as a target waits hidden until it is used. A powerup first
    /// comes after 30 to 60 seconds.
    ///
    /// - Parameter number: The item.
    /// - Throws: `EngineError` when the trace or the link fails.
    mutating func finishSpawningItem(_ number: Int) throws(EngineError) {
        let reach = Vector3(repeating: Self.itemRadius)
        entities[number].shared.minimums = -reach
        entities[number].shared.maximums = reach
        entities[number].state.entityType = EntityType.item.rawValue
        entities[number].state.modelIndex = Int32(entities[number].item ?? 0)
        entities[number].state.modelIndex2 = 0
        entities[number].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[number].touch = .item
        entities[number].use = .item
        let origin = entities[number].state.origin
        if entities[number].spawnFlags & 1 != 0 {
            setOrigin(of: number, to: origin)
        } else {
            var end = origin
            end.z -= 4096
            let query = TraceQuery(start: origin, end: end, box: Bounds(minimum: -reach, maximum: reach), mask: .solid)
            let trace = try services.trace(query, passing: Int32(number), in: &self)
            if trace.result.startsInSolid {
                print(
                    "FinishSpawningItem: %s startsolid at %s\n", .string(entities[number].classname ?? ""),
                    .string(vectorText(origin)))
                return try freeEntity(number)
            }
            entities[number].state.groundEntity = trace.entityNumber
            setOrigin(of: number, to: trace.result.endPosition)
        }
        if entities[number].flags & Self.teamSlaveFlag != 0 || entities[number].targetName != nil {
            entities[number].state.entityFlags |= EntityFlags.hidden.rawValue
            entities[number].shared.contents = 0
            return
        }
        if let index = entities[number].item, GameItem.all[index].kind == .powerup {
            let respawn = 45 + random.signedFraction() * 15
            entities[number].state.entityFlags |= EntityFlags.hidden.rawValue
            entities[number].shared.contents = 0
            entities[number].nextThink = Int32(truncating: Float(level.time) + respawn * 1000)
            entities[number].think = .respawnItem
            return
        }
        try services.link(handle(of: number), in: &self)
    }

    /// Brings back an item, or for a team of items a random one of them, with a sound for a powerup
    /// (`RespawnItem`, `g_items.c`).
    ///
    /// - Parameter number: The item.
    /// - Throws: `EngineError` when a sound or a temporary entity can't be added, and `EngineError.drop` when an
    ///   item of a team has no master.
    mutating func respawnItem(_ number: Int) throws(EngineError) {
        var chosen = number
        if entities[number].team != nil {
            guard let master = entities[number].teamMaster else { throw .drop("RespawnItem: bad teammaster") }
            var members: [Int] = []
            var member: Int? = master
            while let next = member {
                members.append(next)
                member = entities[next].teamChain
            }
            chosen = members[Int(random.next() % Int32(members.count))]
        }
        entities[chosen].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[chosen].state.entityFlags &= ~EntityFlags.hidden.rawValue
        entities[chosen].shared.serverFlags.remove(.noClient)
        try services.link(handle(of: chosen), in: &self)
        if let index = entities[chosen].item {
            let item = GameItem.all[index]
            let isKamikaze = item.kind == .holdable && item.tag == HoldableItem.kamikaze.rawValue
            if item.kind == .powerup || isKamikaze {
                let event: EntityEvent = entities[chosen].speed != 0 ? .generalSound : .globalSound
                let sound = try spawnTemporaryEntity(at: entities[chosen].state.position.base, event: event)
                let name = isKamikaze ? "sound/items/kamikazerespawn.wav" : "sound/items/poweruprespawn.wav"
                entities[sound].state.eventParameter = try soundIndex(name)
                entities[sound].shared.serverFlags.insert(.broadcast)
            }
        }
        addEvent(EntityEvent.itemRespawn.rawValue, parameter: 0, to: chosen)
        entities[chosen].nextThink = 0
    }

    /// Throws an item from a player: forward along its yaw turned by `angle`, and up (`Drop_Item`, `g_items.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - index: The item's place in ``GameItem/all``.
    ///   - angle: Degrees to turn left of where the player faces.
    /// - Returns: The dropped item.
    /// - Throws: `EngineError` when there is no free entity, or a dropped flag's status can't be sent.
    @discardableResult
    mutating func dropItem(from number: Int, item index: Int, angle: Float) throws(EngineError) -> Int {
        var angles = entities[number].state.rotation.base
        angles.y += angle
        angles.x = 0
        var velocity = GameMath.directions(of: angles).forward * 150
        velocity.z += 200 + random.signedFraction() * 50
        return try launchItem(index, from: entities[number].state.position.base, velocity: velocity)
    }

    /// Spawns a dropped item that flies from `origin`, bounces, and goes after 30 seconds, a flag back to its base
    /// (`LaunchItem`,
    /// `g_items.c`).
    ///
    /// - Parameters:
    ///   - index: The item's place in ``GameItem/all``.
    ///   - origin: Where it starts.
    ///   - velocity: How it flies, in units a second.
    /// - Returns: The item's entity.
    /// - Throws: `EngineError` when there is no free entity, or a dropped flag's status can't be sent.
    mutating func launchItem(_ index: Int, from origin: Vector3, velocity: Vector3) throws(EngineError) -> Int {
        let item = GameItem.all[index]
        let dropped = try spawn()
        entities[dropped].state.entityType = EntityType.item.rawValue
        entities[dropped].state.modelIndex = Int32(index)
        entities[dropped].state.modelIndex2 = 1
        entities[dropped].classname = item.className
        entities[dropped].item = index
        let reach = Vector3(repeating: Self.itemRadius)
        entities[dropped].shared.minimums = -reach
        entities[dropped].shared.maximums = reach
        entities[dropped].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[dropped].touch = .item
        setOrigin(of: dropped, to: origin)
        entities[dropped].state.position.kind = TrajectoryKind.gravity.rawValue
        entities[dropped].state.position.time = level.time
        entities[dropped].state.position.delta = velocity
        entities[dropped].state.entityFlags |= EntityFlags.bounceHalf.rawValue
        entities[dropped].nextThink = level.time &+ 30000
        if variable(.gameType).integer == GameType.captureTheFlag.rawValue && item.kind == .team {
            entities[dropped].think = .returnDroppedFlag
            try checkDroppedFlag(dropped)
        } else {
            entities[dropped].think = .freeEntity
        }
        entities[dropped].flags = Self.droppedItemFlag
        try services.link(handle(of: dropped), in: &self)
        return dropped
    }

    /// Drops a dying player's weapon, unless it is the gauntlet, the machine gun or the hook, and outside team
    /// games its powerups with their seconds left (`TossClientItems`, `g_combat.c`).
    ///
    /// A player changing from the machine gun drops the weapon it changes to.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` as ``dropItem(from:item:angle:)`` does.
    mutating func tossItems(of number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let player = clients[client].playerState
        var weapon = entities[number].state.weapon
        if weapon == Weapon.machineGun.rawValue || weapon == Weapon.grapplingHook.rawValue {
            if player.weaponState == WeaponState.dropping.rawValue {
                weapon = Int32(clients[client].persistent.command.weapon)
            }
            if player[.weapons] & (1 << weapon) == 0 { weapon = Weapon.none.rawValue }
        }
        if weapon > Weapon.machineGun.rawValue && weapon != Weapon.grapplingHook.rawValue
            && player[ammunitionFor: weapon] != 0, let kind = Weapon(rawValue: weapon),
            let index = GameItem.index(arming: kind)
        {
            try dropItem(from: number, item: index, angle: 0)
        }
        guard variable(.gameType).integer != GameType.team.rawValue else { return }
        var angle: Float = 45
        for slot in 1..<Powerup.allCases.count where clients[client].playerState.powerups[slot] > level.time {
            guard let powerup = Powerup(rawValue: slot), let index = GameItem.index(granting: powerup) else {
                continue
            }
            let dropped = try dropItem(from: number, item: index, angle: angle)
            entities[dropped].count = max((clients[client].playerState.powerups[slot] &- level.time) / 1000, 1)
            angle += 45
        }
    }
}
