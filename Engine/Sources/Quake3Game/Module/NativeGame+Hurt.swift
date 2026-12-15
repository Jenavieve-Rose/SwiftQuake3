// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Sets up a trigger that hurts what touches it by `dmg`, 5 by default (`SP_trigger_hurt`, `g_trigger.c`).
    ///
    /// Its spawn flags:
    ///
    /// - 1: it starts off, unlinked.
    /// - 2: using it turns it on or off.
    /// - 4: it hurts without a sound.
    /// - 8: nothing protects from it.
    /// - 16: it hurts once a second instead of every frame.
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError` when it can't be shaped or linked or the sound can't be added.
    mutating func spawnHurtTrigger(_ number: Int) throws(EngineError) {
        try initialiseTrigger(number)
        entities[number].noiseIndex = try soundIndex("sound/world/electro.wav")
        entities[number].touch = .hurt
        if entities[number].damage == 0 { entities[number].damage = 5 }
        entities[number].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        if entities[number].spawnFlags & 2 != 0 { entities[number].use = .hurt }
        if entities[number].spawnFlags & 1 == 0 { try services.link(handle(of: number), in: &self) }
    }

    /// Hurts an entity that can be hurt, unless the trigger hurt something too recently (`hurt_touch`,
    /// `g_trigger.c`).
    ///
    /// - Parameters:
    ///   - number: The trigger.
    ///   - other: The entity touching it.
    /// - Throws: `EngineError` as the sound and the damage do.
    mutating func touchHurtTrigger(_ number: Int, by other: Int) throws(EngineError) {
        guard entities[other].takesDamage, entities[number].timestamp <= level.time else { return }
        let flags = entities[number].spawnFlags
        entities[number].timestamp = level.time &+ (flags & 16 != 0 ? 1000 : Self.frameTime)
        if flags & 4 == 0 { try playSound(entities[number].noiseIndex, at: other) }
        try damage(
            other, inflictor: number, attacker: number, amount: entities[number].damage,
            flags: flags & 8 != 0 ? .noProtection : [], method: .triggerHurt)
    }

    /// Turns a hurting trigger on or off by linking or unlinking it (`hurt_use`, `g_trigger.c`).
    ///
    /// - Parameter number: The trigger.
    /// - Throws: `EngineError` when the server can't link it.
    mutating func toggleHurtTrigger(_ number: Int) throws(EngineError) {
        if entities[number].shared.isLinked {
            try services.unlink(handle(of: number), in: &self)
        } else {
            try services.link(handle(of: number), in: &self)
        }
    }

    /// Sets up a timer, which fires its targets every `wait` seconds, give or take `random`, while it is on;
    /// using it turns it on or off (`SP_func_timer`, `g_trigger.c`).
    ///
    /// Its first spawn flag starts it on.
    ///
    /// - Parameter number: The timer.
    mutating func spawnTimer(_ number: Int) {
        entities[number].random = spawnFloat("random", default: "1")
        entities[number].wait = spawnFloat("wait", default: "1")
        entities[number].use = .timer
        entities[number].think = .fireTimer
        if entities[number].random >= entities[number].wait {
            entities[number].random = entities[number].wait - Float(Self.frameTime)
            print("func_timer at %s has random >= wait\n", .string(vectorText(entities[number].state.origin)))
        }
        if entities[number].spawnFlags & 1 != 0 {
            entities[number].nextThink = level.time &+ Self.frameTime
            entities[number].activator = number
        }
        entities[number].shared.serverFlags = .noClient
    }

    /// Fires a timer's targets and sets when it fires next (`func_timer_think`, `g_trigger.c`).
    ///
    /// - Parameter number: The timer.
    /// - Throws: `EngineError` as ``useTargets(of:activator:)`` does.
    mutating func fireTimer(_ number: Int) throws(EngineError) {
        try useTargets(of: number, activator: entities[number].activator)
        let wait = entities[number].wait + random.signedFraction() * entities[number].random
        entities[number].nextThink = time(afterSeconds: wait)
    }

    /// Turns a timer off, or on, firing at once (`func_timer_use`, `g_trigger.c`).
    ///
    /// - Parameters:
    ///   - number: The timer.
    ///   - activator: The entity that used it, which later firings name.
    /// - Throws: `EngineError` as ``fireTimer(_:)`` does.
    mutating func useTimer(_ number: Int, activator: Int?) throws(EngineError) {
        entities[number].activator = activator
        if entities[number].nextThink != 0 {
            entities[number].nextThink = 0
            return
        }
        try fireTimer(number)
    }

    /// Throws a player that touches a jump pad, as its client predicts (`trigger_push_touch`, `g_trigger.c`).
    ///
    /// - Parameters:
    ///   - number: The jump pad.
    ///   - other: The entity touching it.
    mutating func touchJumpPad(_ number: Int, by other: Int) {
        guard let client = entities[other].client else { return }
        clients[client].playerState.touchJumpPad(entities[number].state)
    }
}
