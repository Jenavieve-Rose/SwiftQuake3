// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Gives the player who used a `target_give` each item it targets (`Use_Target_Give`, `g_target.c`).
    ///
    /// Each item is touched for the player, then taken out of the world.
    ///
    /// - Parameters:
    ///   - number: The `target_give`.
    ///   - activator: The entity that used it; only a player gets the items.
    /// - Throws: `EngineError` as ``touchItem(_:by:)`` does.
    mutating func useTargetGive(_ number: Int, activator: Int?) throws(EngineError) {
        guard let activator, entities[activator].client != nil, let name = entities[number].target else { return }
        var next: Int?
        while let item = find(name, after: next, in: \.targetName) {
            next = item
            guard entities[item].item != nil else { continue }
            try touchItem(item, by: activator)
            entities[item].nextThink = 0
            try services.unlink(handle(of: item), in: &self)
        }
    }

    /// Takes every powerup from the player who used a `target_remove_powerups`, returning a flag it carries
    /// (`Use_target_remove_powerups`, `g_target.c`).
    ///
    /// - Parameter activator: The entity that used it; only a player loses its powerups.
    /// - Throws: `EngineError` when the player carries a flag and its return fails.
    mutating func removePowerups(of activator: Int?) throws(EngineError) {
        guard let activator, let client = entities[activator].client else { return }
        let powerups = clients[client].playerState.powerups
        if powerups[Int(Powerup.redFlag.rawValue)] != 0 {
            try returnFlag(of: .red)
        } else if powerups[Int(Powerup.blueFlag.rawValue)] != 0 {
            try returnFlag(of: .blue)
        } else if powerups[Int(Powerup.neutralFlag.rawValue)] != 0 {
            try returnFlag(of: .free)
        }
        clients[client].playerState.powerups = .zero
    }

    /// Sets up a `target_delay`, which fires its targets `delay` seconds after it is used, or `wait` seconds when
    /// it has no `delay`, give or take `random` (`SP_target_delay`, `g_target.c`).
    ///
    /// - Parameter number: The entity.
    mutating func spawnTargetDelay(_ number: Int) {
        let delay = spawnString("delay", default: "0")
        entities[number].wait = QVMLibrary.float(from: delay.value ?? "")
        if !delay.isPresent { entities[number].wait = spawnFloat("wait", default: "1") }
        if entities[number].wait == 0 { entities[number].wait = 1 }
        entities[number].use = .delay
    }

    /// Sets when a `target_delay` fires (`Use_Target_Delay`, `g_target.c`).
    ///
    /// - Parameters:
    ///   - number: The `target_delay`.
    ///   - activator: The entity that used it, which the firing names.
    mutating func useTargetDelay(_ number: Int, activator: Int?) {
        let wait = entities[number].wait + entities[number].random * random.signedFraction()
        entities[number].nextThink = time(afterSeconds: wait)
        entities[number].think = .fireDelayed
        entities[number].activator = activator
    }

    /// Shows the message of a `target_print` in the middle of the screen (`Use_Target_Print`, `g_target.c`).
    ///
    /// Its third spawn flag shows it only to the player who used it; otherwise its first two show it to the red
    /// and blue teams, or with neither to everyone.
    ///
    /// - Parameters:
    ///   - number: The `target_print`.
    ///   - activator: The entity that used it.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func useTargetPrint(_ number: Int, activator: Int?) throws(EngineError) {
        let command = QVMFormat.format("cp \"%s\"", .string(entities[number].message ?? ""))
        let flags = entities[number].spawnFlags
        if let activator, entities[activator].client != nil, flags & 4 != 0 {
            return try services.sendServerCommand(command, to: activator, in: &self)
        }
        if flags & 3 != 0 {
            if flags & 1 != 0 { try sendTeamCommand(.red, command) }
            if flags & 2 != 0 { try sendTeamCommand(.blue, command) }
            return
        }
        try services.sendServerCommand(command, to: nil, in: &self)
    }

    /// Sets up a speaker, which plays `noise` when used or loops it (`SP_target_speaker`, `g_target.c`).
    ///
    /// Its spawn flags:
    ///
    /// - 1: it starts looping.
    /// - 2: it can loop, but starts off.
    /// - 4: it plays everywhere at full volume.
    /// - 8: it plays on the player who used it; a noise that starts with `*` sets this.
    ///
    /// The `wait` and `random` in tenths of a second go in the frame and the client number, for the clients'
    /// own repeats.
    ///
    /// - Parameter number: The speaker.
    /// - Throws: `EngineError.drop` when it has no `noise`, and `EngineError` when the sound can't be added or
    ///   it can't be linked.
    mutating func spawnSpeaker(_ number: Int) throws(EngineError) {
        entities[number].wait = spawnFloat("wait", default: "0")
        entities[number].random = spawnFloat("random", default: "0")
        let noise = spawnString("noise", default: "NOSOUND")
        guard noise.isPresent, let name = noise.value else {
            let origin = vectorText(entities[number].state.origin)
            throw .drop(QVMFormat.format("target_speaker without a noise key at %s", .string(origin)))
        }
        if name.gameBytes.first == UInt8(ascii: "*") { entities[number].spawnFlags |= 8 }
        let path = name.gameBytes.contains(".wav".gameBytes) ? name : name + ".wav"
        // id copies the name into a MAX_QPATH buffer, which keeps 63 bytes.
        let sound = try soundIndex(String(gameBytes: path.gameBytes.prefix(Self.pathCapacity - 1)))
        entities[number].noiseIndex = sound
        entities[number].state.entityType = EntityType.speaker.rawValue
        entities[number].state.eventParameter = sound
        entities[number].state.frame = Int32(truncating: entities[number].wait * 10)
        entities[number].state.clientNumber = Int32(truncating: entities[number].random * 10)
        if entities[number].spawnFlags & 1 != 0 { entities[number].state.loopSound = sound }
        entities[number].use = .speaker
        if entities[number].spawnFlags & 4 != 0 { entities[number].shared.serverFlags.insert(.broadcast) }
        entities[number].state.position.base = entities[number].state.origin
        try services.link(handle(of: number), in: &self)
    }

    /// Turns a looping speaker on or off, or plays its sound once (`Use_Target_Speaker`, `g_target.c`).
    ///
    /// - Parameters:
    ///   - number: The speaker.
    ///   - activator: The entity that used it, on which a sound for the activator plays.
    mutating func useSpeaker(_ number: Int, activator: Int?) {
        let flags = entities[number].spawnFlags
        let sound = entities[number].noiseIndex
        if flags & 3 != 0 {
            entities[number].state.loopSound = entities[number].state.loopSound != 0 ? 0 : sound
        } else if flags & 8 != 0 {
            if let activator { addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: activator) }
        } else if flags & 4 != 0 {
            addEvent(EntityEvent.globalSound.rawValue, parameter: sound, to: number)
        } else {
            addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: number)
        }
    }

    /// Teleports the player who used a `target_teleporter` to its target (`target_teleporter_use`,
    /// `g_target.c`).
    ///
    /// - Parameters:
    ///   - number: The `target_teleporter`.
    ///   - activator: The entity that used it; only a player is teleported.
    /// - Throws: `EngineError` as ``teleport(_:to:facing:)`` does.
    mutating func useTargetTeleporter(_ number: Int, activator: Int?) throws(EngineError) {
        guard let activator, entities[activator].client != nil else { return }
        guard let destination = pickTarget(named: entities[number].target) else {
            print("Couldn't find teleporter destination\n")
            return
        }
        try teleport(activator, to: entities[destination].state.origin, facing: entities[destination].state.angles)
    }

    /// Fires a relay's targets, or one of them at random when its third spawn flag is set (`target_relay_use`,
    /// `g_target.c`).
    ///
    /// Its first spawn flag lets only the red team's players use it, its second only the blue's.
    ///
    /// - Parameters:
    ///   - number: The relay.
    ///   - activator: The entity that used it.
    /// - Throws: `EngineError` as the targets' use functions do.
    mutating func useRelay(_ number: Int, activator: Int?) throws(EngineError) {
        let flags = entities[number].spawnFlags
        if let activator, let client = entities[activator].client {
            let team = clients[client].session.team
            if flags & 1 != 0 && team != Team.red.rawValue { return }
            if flags & 2 != 0 && team != Team.blue.rawValue { return }
        }
        if flags & 4 != 0 {
            if let target = pickTarget(named: entities[number].target), let use = entities[target].use {
                try run(use, of: target, other: number, activator: activator)
            }
            return
        }
        try useTargets(of: number, activator: activator)
    }

    /// Gives each `target_location` its place in the location configuration strings, once every one has
    /// spawned (`target_location_linkup`, `g_target.c`).
    ///
    /// A location's number is kept in its health, and the locations are chained from the level's head, the last
    /// first.
    ///
    /// - Throws: `EngineError` when the server stops the module.
    mutating func linkLocations() throws(EngineError) {
        guard !level.isLocationLinked else { return }
        level.isLocationLinked = true
        level.locationHead = nil
        try services.setConfigurationString("unknown", at: GameConfigurationStrings.locations, in: &self)
        var count: Int32 = 1
        for number in 0..<level.entityCount
        where entities[number].classname?.matchesIgnoringCase("target_location") == true {
            entities[number].health = count
            try services.setConfigurationString(
                entities[number].message ?? "", at: GameConfigurationStrings.locations + Int(count), in: &self)
            count &+= 1
            entities[number].nextTrain = level.locationHead
            level.locationHead = number
        }
    }
}
