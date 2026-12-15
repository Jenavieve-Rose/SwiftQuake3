// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Gives an entity the shape of its `model`, a part of the map (`trap_SetBrushModel`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError.drop` when it has no model or the map has no such part.
    mutating func setMapModel(of number: Int) throws(EngineError) {
        guard let model = entities[number].model else { throw .drop("SV_SetBrushModel: NULL") }
        try services.setMapModel(model, of: handle(of: number), in: &self)
    }

    /// Gives a trigger its shape, its direction and trigger contents, and hides it from clients (`InitTrigger`,
    /// `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError.drop` when it has no model.
    mutating func initialiseTrigger(_ number: Int) throws(EngineError) {
        if entities[number].state.angles != .zero {
            entities[number].moveDirection = Self.moveDirection(clearing: &entities[number].state.angles)
        }
        try setMapModel(of: number)
        entities[number].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[number].shared.serverFlags = .noClient
    }

    /// Returns `time` plus `seconds`, as id's `level.time + seconds * 1000` works it out in floating point.
    ///
    /// - Parameter seconds: The wait, in seconds.
    /// - Returns: The time, in milliseconds.
    func time(afterSeconds seconds: Float) -> Int32 {
        Int32(truncating: Float(level.time) + seconds * 1000)
    }

    /// Sets up a trigger that fires its targets when a player touches it or it is used, then waits `wait`
    /// seconds, give or take `random` (`SP_trigger_multiple`, `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError` when it can't be shaped or linked.
    mutating func spawnMultipleTrigger(_ number: Int) throws(EngineError) {
        entities[number].wait = spawnFloat("wait", default: "0.5")
        entities[number].random = spawnFloat("random", default: "0")
        if entities[number].random >= entities[number].wait && entities[number].wait >= 0 {
            entities[number].random = entities[number].wait - Float(Self.frameTime)
            print("trigger_multiple has random >= wait\n")
        }
        entities[number].touch = .multiple
        entities[number].use = .multiple
        try initialiseTrigger(number)
        try services.link(handle(of: number), in: &self)
    }

    /// Fires a trigger's targets unless it is waiting or is for the other team, then makes it wait, or frees it
    /// when it fires once (`multi_trigger`, `g_trigger.c`).
    ///
    /// Its first spawn flag lets only the red team fire it, its second only the blue.
    ///
    /// - Parameters:
    ///   - number: The trigger.
    ///   - activator: The entity that fired it.
    /// - Throws: `EngineError` as ``useTargets(of:activator:)`` does.
    mutating func fireMultipleTrigger(_ number: Int, activator: Int) throws(EngineError) {
        entities[number].activator = activator
        guard entities[number].nextThink == 0 else { return }
        if let client = entities[activator].client {
            let team = clients[client].session.team
            if entities[number].spawnFlags & 1 != 0 && team != Team.red.rawValue { return }
            if entities[number].spawnFlags & 2 != 0 && team != Team.blue.rawValue { return }
        }
        try useTargets(of: number, activator: activator)
        if entities[number].wait > 0 {
            entities[number].think = .endWait
            let wait = entities[number].wait + entities[number].random * random.signedFraction()
            entities[number].nextThink = time(afterSeconds: wait)
        } else {
            entities[number].touch = nil
            entities[number].nextThink = level.time &+ Self.frameTime
            entities[number].think = .freeEntity
        }
    }

    /// Sets up a trigger that fires its targets once, 300 milliseconds into the level (`SP_trigger_always`,
    /// `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    mutating func spawnAlwaysTrigger(_ number: Int) {
        entities[number].nextThink = level.time &+ 300
        entities[number].think = .fireAlways
    }

    /// Sets up a jump pad, which clients predict; its velocity is worked out a frame later (`SP_trigger_push`,
    /// `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError` when it can't be shaped or linked or the sound can't be added.
    mutating func spawnPushTrigger(_ number: Int) throws(EngineError) {
        try initialiseTrigger(number)
        entities[number].shared.serverFlags.remove(.noClient)
        _ = try soundIndex("sound/world/jumppad.wav")
        entities[number].state.entityType = EntityType.pushTrigger.rawValue
        entities[number].touch = .push
        entities[number].think = .aimAtTarget
        entities[number].nextThink = level.time &+ Self.frameTime
        try services.link(handle(of: number), in: &self)
    }

    /// Works out the velocity that throws a player from the middle of a pusher to the top of its leap at the
    /// target, kept in its second origin (`AimAtTarget`, `g_trigger.c`).
    ///
    /// A pusher without a target, or whose target is no higher, is freed.
    ///
    /// - Parameter number: The jump pad or `target_push`.
    /// - Throws: `EngineError` when the pusher has to be freed.
    mutating func aimAtTarget(_ number: Int) throws(EngineError) {
        let origin = (entities[number].shared.worldMinimums + entities[number].shared.worldMaximums) * 0.5
        guard let target = pickTarget(named: entities[number].target) else { return try freeEntity(number) }
        let height = entities[target].state.origin.z - origin.z
        let gravity = variable(.gravity).value
        let time = (height / (0.5 * gravity)).squareRoot()
        if time == 0 { return try freeEntity(number) }
        var velocity = entities[target].state.origin - origin
        velocity.z = 0
        let distance = velocity.normalize()
        velocity *= distance / time
        velocity.z = time * gravity
        entities[number].state.origin2 = velocity
    }

    /// Sets up a `target_push`, which throws the player who uses it along its angles at `speed`, or at its
    /// target (`SP_target_push`, `g_trigger.c`).
    ///
    /// Its first spawn flag plays the jump pad's sound instead of the wind.
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when a sound can't be added.
    mutating func spawnTargetPush(_ number: Int) throws(EngineError) {
        if entities[number].speed == 0 { entities[number].speed = 1000 }
        let direction = Self.moveDirection(clearing: &entities[number].state.angles)
        entities[number].state.origin2 = direction * entities[number].speed
        let sound = entities[number].spawnFlags & 1 != 0 ? "sound/world/jumppad.wav" : "sound/misc/windfly.wav"
        entities[number].noiseIndex = try soundIndex(sound)
        if entities[number].target != nil {
            entities[number].shared.worldMinimums = entities[number].state.origin
            entities[number].shared.worldMaximums = entities[number].state.origin
            entities[number].think = .aimAtTarget
            entities[number].nextThink = level.time &+ Self.frameTime
        }
        entities[number].use = .targetPush
    }

    /// Throws a walking player without flight along the velocity of a `target_push`, with its sound at most every 1.5
    /// seconds (`Use_target_push`, `g_trigger.c`).
    ///
    /// - Parameters:
    ///   - number: The `target_push`.
    ///   - activator: The entity that used it; only a player is thrown.
    /// - Throws: `EngineError` when there is no free entity for the sound.
    mutating func useTargetPush(_ number: Int, activator: Int?) throws(EngineError) {
        guard let activator, let client = entities[activator].client else { return }
        let player = clients[client].playerState
        guard player.movementType == MovementType.normal.rawValue,
            player.powerups[Int(Powerup.flight.rawValue)] == 0
        else { return }
        clients[client].playerState.velocity = entities[number].state.origin2
        if entities[activator].flySoundDebounceTime < level.time {
            entities[activator].flySoundDebounceTime = level.time &+ 1500
            try playSound(entities[number].noiseIndex, at: activator)
        }
    }

    /// Sets up a teleporter, which clients predict unless its first spawn flag keeps it for spectators
    /// (`SP_trigger_teleport`, `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError` when it can't be shaped or linked or the sound can't be added.
    mutating func spawnTeleportTrigger(_ number: Int) throws(EngineError) {
        try initialiseTrigger(number)
        if entities[number].spawnFlags & 1 != 0 {
            entities[number].shared.serverFlags.insert(.noClient)
        } else {
            entities[number].shared.serverFlags.remove(.noClient)
        }
        _ = try soundIndex("sound/world/jumppad.wav")
        entities[number].state.entityType = EntityType.teleportTrigger.rawValue
        entities[number].touch = .teleporter
        try services.link(handle(of: number), in: &self)
    }

    /// Teleports a living player to the teleporter's target (`trigger_teleporter_touch`, `g_trigger.c`).
    ///
    /// - Parameters:
    ///   - number: The teleporter.
    ///   - other: The entity touching it.
    /// - Throws: `EngineError` as ``teleport(_:to:facing:)`` does.
    mutating func touchTeleporter(_ number: Int, by other: Int) throws(EngineError) {
        guard let client = entities[other].client,
            clients[client].playerState.movementType != MovementType.dead.rawValue
        else { return }
        if entities[number].spawnFlags & 1 != 0 && clients[client].session.team != Team.spectator.rawValue {
            return
        }
        guard let destination = pickTarget(named: entities[number].target) else {
            print("Couldn't find teleporter destination\n")
            return
        }
        try teleport(other, to: entities[destination].state.origin, facing: entities[destination].state.angles)
    }
}
