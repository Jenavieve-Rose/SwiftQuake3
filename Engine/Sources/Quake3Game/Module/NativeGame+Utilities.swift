// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The most shader remaps a level keeps (`MAX_SHADER_REMAPS`, `g_utils.c`).
    static let shaderRemapLimit = 128

    /// The most entities ``pickTarget(named:)`` chooses among (`MAXCHOICES`, `g_utils.c`).
    static let targetChoiceLimit = 32

    /// Shows one shader in place of another from a time on, or changes the remap of a shader already remapped
    /// (`AddRemap`, `g_utils.c`).
    ///
    /// A level keeps at most ``shaderRemapLimit`` remaps; id passes over any more without a word.
    ///
    /// - Parameters:
    ///   - old: The shader replaced, matched without regard to case.
    ///   - new: The shader shown in its place.
    ///   - timeOffset: The level time, in seconds, its animation starts at.
    mutating func addShaderRemap(_ old: String, to new: String, timeOffset: Float) {
        if let index = shaderRemaps.firstIndex(where: { $0.old.matchesIgnoringCase(old) }) {
            shaderRemaps[index].new = new
            shaderRemaps[index].timeOffset = timeOffset
        } else if shaderRemaps.count < Self.shaderRemapLimit {
            shaderRemaps.append(ShaderRemap(old: old, new: new, timeOffset: timeOffset))
        }
    }

    /// Returns the shader state configuration string: `old=new:time@` for each remap
    /// (`BuildShaderStateConfig`, `g_utils.c`).
    ///
    /// Each part is cut, as id's `Com_sprintf` cuts it, to 132 bytes, and the whole to 4,095.
    ///
    /// - Returns: The text.
    func shaderStateText() -> String {
        var text: [UInt8] = []
        for remap in shaderRemaps {
            let part = QVMFormat.format(
                "%s=%s:%5.2f@", arguments: [.string(remap.old), .string(remap.new), .float(remap.timeOffset)])
            text += part.gameBytes.prefix(Self.remapPartCapacity - 1)
        }
        return String(gameBytes: Array(text.prefix(Self.shaderStateCapacity - 1)))
    }

    /// The size of the buffer id formats one remap in: two paths and five bytes.
    static let remapPartCapacity = 64 * 2 + 5

    /// The size of id's buffer for the shader state (`MAX_STRING_CHARS*4`).
    static let shaderStateCapacity = 1024 * 4

    /// Sends a command to every connected client on a team (`G_TeamCommand`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - team: The team.
    ///   - command: The command.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func sendTeamCommand(_ team: Team, _ command: String) throws(EngineError) {
        for client in 0..<Int(level.maximumClients)
        where clients[client].persistent.connection == .connected && clients[client].session.team == team.rawValue {
            try services.sendServerCommand(command, to: client, in: &self)
        }
    }

    /// Returns the next entity in use after `start` whose target name matches `name`, ignoring case (`G_Find`
    /// with `FOFS(targetname)`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - start: The entity to search after, or `nil` to search from the first.
    ///   - field: The text to compare, such as the target name or the class name.
    /// - Returns: The entity's number, or `nil` when no later entity matches.
    func find(_ name: String, after start: Int?, in field: KeyPath<GameEntity, String?>) -> Int? {
        var number = start.map { $0 + 1 } ?? 0
        while number < level.entityCount {
            let entity = entities[number]
            if entity.isInUse, let text = entity[keyPath: field], text.matchesIgnoringCase(name) { return number }
            number += 1
        }
        return nil
    }

    /// Returns one of the first 32 entities with a target name, chosen with the module's `rand`
    /// (`G_PickTarget`, `g_utils.c`).
    ///
    /// - Parameter name: The target name, or `nil`, which id's callers may pass.
    /// - Returns: The entity's number, or `nil` when there is none, which is printed.
    mutating func pickTarget(named name: String?) -> Int? {
        guard let name else {
            print("G_PickTarget called with NULL targetname\n")
            return nil
        }
        var choices: [Int] = []
        var number: Int?
        while choices.count < Self.targetChoiceLimit, let next = find(name, after: number, in: \.targetName) {
            choices.append(next)
            number = next
        }
        guard !choices.isEmpty else {
            print("G_PickTarget: target %s not found\n", .string(name))
            return nil
        }
        return choices[Int(random.next() % Int32(choices.count))]
    }

    /// Returns a vector as whole numbers in brackets, such as `(12 -3 40)` (`vtos`, `g_utils.c`).
    ///
    /// - Parameter vector: The vector; each axis is cut towards zero.
    /// - Returns: The text.
    func vectorText(_ vector: Vector3) -> String {
        formatted(
            capacity: 32, "(%i %i %i)", .integer(Int32(truncating: vector.x)), .integer(Int32(truncating: vector.y)),
            .integer(Int32(truncating: vector.z)))
    }

    /// Remaps the entity's shader, then uses each entity its target names (`G_UseTargets`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - number: The entity, or `nil`, which does nothing.
    ///   - activator: The entity that set it off, such as the player who pressed a button.
    /// - Throws: `EngineError` when the server stops the module or a use function fails.
    mutating func useTargets(of number: Int?, activator: Int?) throws(EngineError) {
        guard let number else { return }
        let entity = entities[number]
        if let old = entity.targetShaderName, let new = entity.targetShaderNewName {
            addShaderRemap(old, to: new, timeOffset: Float(level.time) * Float(0.001))
            try services.setConfigurationString(
                shaderStateText(), at: GameConfigurationStrings.shaderState, in: &self)
        }
        guard let target = entity.target else { return }
        var found: Int?
        while let next = find(target, after: found, in: \.targetName) {
            found = next
            if next == number {
                print("WARNING: Entity used itself.\n")
            } else if let use = entities[next].use {
                try run(use, of: next, other: number, activator: activator)
            }
            if !entities[number].isInUse {
                print("entity was removed while using targets\n")
                return
            }
        }
    }

    /// Returns the direction an editor's angles stand for, and clears the angles (`G_SetMovedir`, `g_utils.c`).
    ///
    /// A yaw of -1 means straight up, and -2 straight down.
    ///
    /// - Parameter angles: The angles, which become zero.
    /// - Returns: The direction, of length 1.
    static func moveDirection(clearing angles: inout Vector3) -> Vector3 {
        defer { angles = .zero }
        if angles == Vector3(0, -1, 0) { return Vector3(0, 0, 1) }
        if angles == Vector3(0, -2, 0) { return Vector3(0, 0, -1) }
        return GameMath.directions(of: angles).forward
    }

    /// Returns whether an entity past the clients' is free (`G_EntitiesFree`, `g_utils.c`).
    ///
    /// - Returns: `true` if one of them is out of use; otherwise, `false`.
    func hasFreeEntity() -> Bool {
        (Self.clientLimit..<max(Self.clientLimit, level.entityCount)).contains { !entities[$0].isInUse }
    }

    /// Spawns an entity that is only an event, freed once the event is sent (`G_TempEntity`, `g_utils.c`).
    ///
    /// The origin is cut to whole units, toward zero, as the module's `SnapVector` macro cuts it.
    ///
    /// - Parameters:
    ///   - origin: Where the event happens.
    ///   - event: The event.
    /// - Returns: The entity's number.
    /// - Throws: `EngineError.drop` when no entity is free, and `EngineError` when the server can't link it.
    mutating func spawnTemporaryEntity(at origin: Vector3, event: EntityEvent) throws(EngineError) -> Int {
        try spawnTemporaryEntity(at: origin, event: event.rawValue)
    }

    /// Spawns an entity that is only an event given as its number, which may carry sequence bits (`G_TempEntity`,
    /// `g_utils.c`).
    ///
    /// - Parameters:
    ///   - origin: Where the event happens.
    ///   - event: The event's number.
    /// - Returns: The entity's number.
    /// - Throws: `EngineError.drop` when no entity is free, and `EngineError` when the server can't link it.
    mutating func spawnTemporaryEntity(at origin: Vector3, event: Int32) throws(EngineError) -> Int {
        let number = try spawn()
        entities[number].state.entityType = EntityType.events.rawValue &+ event
        entities[number].classname = "tempEntity"
        entities[number].eventTime = level.time
        entities[number].freeAfterEvent = true
        setOrigin(of: number, to: GameMath.truncated(origin))
        try services.link(handle(of: number), in: &self)
        return number
    }

    /// Kills every player that a player's box would touch at its origin (`G_KillBox`, `g_utils.c`).
    ///
    /// - Parameter number: The player's entity, unlinked.
    /// - Throws: `EngineError` when the server can't list the entities, or as
    ///   ``damage(_:inflictor:attacker:direction:point:amount:flags:method:)`` does.
    mutating func killBox(of number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let origin = clients[client].playerState.origin
        let box = Bounds(
            minimum: origin + entities[number].shared.minimums, maximum: origin + entities[number].shared.maximums)
        for hit in try services.entities(in: box, limit: entities.count, in: &self)
        where entities[hit].client != nil {
            try damage(
                hit, inflictor: number, attacker: number, amount: 100_000, flags: .noProtection, method: .telefrag)
        }
    }

    /// Adds an event that the client of a player entity predicts (`G_AddPredictableEvent`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - parameter: What goes with it.
    ///   - number: The entity; one that isn't a player's is passed over.
    mutating func addPredictableEvent(_ event: EntityEvent, parameter: Int32, to number: Int) {
        guard let client = entities[number].client else { return }
        clients[client].playerState.addPredictableEvent(event, parameter: parameter)
    }

    /// Adds an event to an entity, or to its player's state, counting it in the sequence bits
    /// (`G_AddEvent`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - event: The event's number; 0 is printed and passed over.
    ///   - parameter: What goes with it.
    ///   - number: The entity.
    mutating func addEvent(_ event: Int32, parameter: Int32, to number: Int) {
        guard event != 0 else {
            print("G_AddEvent: zero event added for entity %i\n", .integer(entities[number].state.number))
            return
        }
        let step = EntityEvent.sequenceBits & -EntityEvent.sequenceBits
        if let client = entities[number].client {
            let bits = (clients[client].playerState.externalEvent & EntityEvent.sequenceBits) &+ step
            clients[client].playerState.externalEvent = event | (bits & EntityEvent.sequenceBits)
            clients[client].playerState.externalEventParameter = parameter
            clients[client].playerState.externalEventTime = level.time
        } else {
            let bits = (entities[number].state.event & EntityEvent.sequenceBits) &+ step
            entities[number].state.event = event | (bits & EntityEvent.sequenceBits)
            entities[number].state.eventParameter = parameter
        }
        entities[number].eventTime = level.time
    }

    /// Plays a sound at an entity's place, through an event entity (`G_Sound`, `g_utils.c`).
    ///
    /// id's `channel` is unused, so it isn't taken.
    ///
    /// - Parameters:
    ///   - sound: The sound's configuration index.
    ///   - number: The entity.
    /// - Throws: `EngineError` as ``spawnTemporaryEntity(at:event:)`` does.
    mutating func playSound(_ sound: Int32, at number: Int) throws(EngineError) {
        let temporary = try spawnTemporaryEntity(at: entities[number].shared.origin, event: .generalSound)
        entities[temporary].state.eventParameter = sound
    }
}
