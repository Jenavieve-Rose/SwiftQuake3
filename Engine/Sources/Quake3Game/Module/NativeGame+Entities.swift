// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The entity flag of every member of a team but the first (`FL_TEAMSLAVE`, `g_local.h`).
    static let teamSlaveFlag: Int32 = 0x400

    /// The number after the last entity the game may use for itself (`ENTITYNUM_MAX_NORMAL`).
    static let lastNormalEntity = EntityState.maximumCount - 2

    /// Returns the handle the engine's calls take for an entity.
    ///
    /// - Parameter number: The entity's number.
    /// - Returns: The handle, which for the native module is the number.
    func handle(of number: Int) -> GameEntityHandle { GameEntityHandle(rawValue: Int32(truncatingIfNeeded: number)) }

    /// Finds a free entity, or adds one at the end, and starts it (`G_Spawn`, `g_utils.c`).
    ///
    /// Slots below 64 belong to clients. A slot freed less than a second ago is passed over, so that clients don't
    /// see one entity turn into another, unless the level started less than two seconds before it was freed or
    /// there is no other.
    ///
    /// - Returns: The entity's number.
    /// - Throws: `EngineError.drop` when every entity is in use (`G_Spawn: no free entities`).
    mutating func spawn() throws(EngineError) -> Int {
        var number = Self.clientLimit
        for isForced in [false, true] {
            number = Self.clientLimit
            while number < level.entityCount {
                let entity = entities[number]
                if !entity.isInUse
                    && (isForced || entity.freeTime <= level.startTime &+ 2000 || level.time &- entity.freeTime >= 1000)
                {
                    initialiseEntity(number)
                    return number
                }
                number += 1
            }
            if number != entities.count { break }
        }
        if number == Self.lastNormalEntity {
            for index in entities.indices {
                print("%4i: %s\n", .integer(Int32(index)), .string(entities[index].classname))
            }
            throw .drop("G_Spawn: no free entities")
        }
        level.entityCount += 1
        services.locateEntities(count: level.entityCount)
        initialiseEntity(number)
        return number
    }

    /// Marks an entity as in use with no class (`G_InitGentity`, `g_utils.c`).
    ///
    /// - Parameter number: The entity's number.
    mutating func initialiseEntity(_ number: Int) {
        entities[number].isInUse = true
        entities[number].classname = "noclass"
        entities[number].state.number = Int32(number)
        entities[number].shared.owner = Int32(Self.noEntity)
    }

    /// Takes an entity out of the world and, unless it is never freed, clears it (`G_FreeEntity`, `g_utils.c`).
    ///
    /// - Parameter number: The entity's number.
    /// - Throws: `EngineError` when the server can't unlink it.
    mutating func freeEntity(_ number: Int) throws(EngineError) {
        try services.unlink(handle(of: number), in: &self)
        guard !entities[number].neverFree else { return }
        // id clears the whole entity, its client pointer included.
        entities[number] = GameEntity()
        entities[number].classname = "freed"
        entities[number].freeTime = level.time
    }

    /// Puts an entity at a fixed place (`G_SetOrigin`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - origin: Where it is.
    mutating func setOrigin(of number: Int, to origin: Vector3) {
        entities[number].state.position = Trajectory()
        entities[number].state.position.base = origin
        entities[number].state.position.kind = TrajectoryKind.stationary.rawValue
        entities[number].shared.origin = origin
    }

    /// Returns the index of a name in a range of configuration strings, adding it when it isn't there and
    /// `isCreating` is set (`G_FindConfigstringIndex`, `g_utils.c`).
    ///
    /// - Parameters:
    ///   - name: The name; empty is index 0.
    ///   - start: The index of the range's entry 0.
    ///   - count: How many entries the range has, entry 0 included.
    ///   - isCreating: Whether to add a name that isn't there.
    /// - Returns: The name's index in the range, or 0 when it isn't there and isn't added.
    /// - Throws: `EngineError.drop` when the range is full, or a configuration string can't be read or set.
    mutating func configurationIndex(
        of name: String, from start: Int, count: Int, isCreating: Bool
    ) throws(EngineError) -> Int32 {
        guard !name.isEmpty else { return 0 }
        var index = 1
        while index < count {
            let text = try services.configurationString(at: start + index)
            if text.isEmpty { break }
            if text == name { return Int32(index) }
            index += 1
        }
        guard isCreating else { return 0 }
        guard index != count else { throw .drop("G_FindConfigstringIndex: overflow") }
        try services.setConfigurationString(name, at: start + index, in: &self)
        return Int32(index)
    }

    /// Returns a model's index, adding it when the level doesn't use it yet (`G_ModelIndex`, `g_utils.c`).
    ///
    /// - Parameter name: The model's path.
    /// - Returns: The index.
    /// - Throws: `EngineError.drop` when there are too many models.
    mutating func modelIndex(_ name: String) throws(EngineError) -> Int32 {
        try configurationIndex(
            of: name, from: GameConfigurationStrings.models, count: GameConfigurationStrings.modelCount,
            isCreating: true)
    }

    /// Returns a sound's index, adding it when the level doesn't use it yet (`G_SoundIndex`, `g_utils.c`).
    ///
    /// - Parameter name: The sound's path.
    /// - Returns: The index.
    /// - Throws: `EngineError.drop` when there are too many sounds.
    mutating func soundIndex(_ name: String) throws(EngineError) -> Int32 {
        try configurationIndex(
            of: name, from: GameConfigurationStrings.sounds, count: GameConfigurationStrings.soundCount,
            isCreating: true)
    }

    /// Chains together the entities with the same `team` key, such as the parts of a door
    /// (`G_FindTeams`, `g_utils.c`).
    ///
    /// The first of each team is its master; the others get ``teamSlaveFlag``, are chained after the master in
    /// reverse order, and give their target name to the master so that only it is targeted.
    mutating func findTeams() {
        var teamCount: Int32 = 0
        var memberCount: Int32 = 0
        for master in 1..<level.entityCount {
            let entity = entities[master]
            guard entity.isInUse, let team = entity.team, entity.flags & Self.teamSlaveFlag == 0 else { continue }
            entities[master].teamMaster = master
            teamCount += 1
            memberCount += 1
            for member in (master + 1)..<max(level.entityCount, master + 1) {
                let other = entities[member]
                guard other.isInUse, other.team == team, other.flags & Self.teamSlaveFlag == 0 else { continue }
                memberCount += 1
                entities[member].teamChain = entities[master].teamChain
                entities[master].teamChain = member
                entities[member].teamMaster = master
                entities[member].flags |= Self.teamSlaveFlag
                if let name = other.targetName {
                    entities[master].targetName = name
                    entities[member].targetName = nil
                }
            }
        }
        print("%i teams with %i entities\n", .integer(teamCount), .integer(memberCount))
    }
}
