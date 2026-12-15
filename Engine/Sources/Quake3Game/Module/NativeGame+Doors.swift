// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns the second position of a mover that slides along its angles by its size less `lip`.
    ///
    /// The angles become the mover's direction and are cleared.
    ///
    /// - Parameters:
    ///   - number: The door or button, its shape already set.
    ///   - lip: How much of it stays out at the end, in units.
    /// - Returns: Its first position moved along its direction.
    private mutating func slidPosition(of number: Int, lip: Float) -> Vector3 {
        entities[number].moveDirection = Self.moveDirection(clearing: &entities[number].state.angles)
        let direction = entities[number].moveDirection
        let along = Vector3(abs(direction.x), abs(direction.y), abs(direction.z))
        let size = entities[number].shared.maximums - entities[number].shared.minimums
        let distance = along.x * size.x + along.y * size.y + along.z * size.z - lip
        return entities[number].firstPosition + direction * distance
    }

    /// Sets up a door, which slides along its angles by its size less `lip` (`SP_func_door`, `g_mover.c`).
    ///
    /// A door that is shot open (`health`) or used by a target name gets no trigger; any other gets one around
    /// its whole team a frame later. Its first spawn flag starts it open, its third makes it a crusher that
    /// doesn't turn back.
    ///
    /// - Parameter number: The door.
    /// - Throws: `EngineError` when a sound or its shape can't be added or it can't be linked.
    mutating func spawnDoor(_ number: Int) throws(EngineError) {
        let start = try soundIndex("sound/movers/doors/dr1_strt.wav")
        entities[number].soundFirstToSecond = start
        entities[number].soundSecondToFirst = start
        let end = try soundIndex("sound/movers/doors/dr1_end.wav")
        entities[number].soundAtFirstPosition = end
        entities[number].soundAtSecondPosition = end
        entities[number].blocked = .door
        if entities[number].speed == 0 { entities[number].speed = 400 }
        if entities[number].wait == 0 { entities[number].wait = 2 }
        entities[number].wait *= 1000
        let lip = spawnFloat("lip", default: "8")
        entities[number].damage = spawnInteger("dmg", default: "2")
        entities[number].firstPosition = entities[number].state.origin
        try setMapModel(of: number)
        entities[number].secondPosition = slidPosition(of: number, lip: lip)
        if entities[number].spawnFlags & 1 != 0 {
            entities[number].firstPosition = entities[number].secondPosition
            entities[number].secondPosition = entities[number].state.origin
        }
        try initialiseMover(number)
        entities[number].nextThink = level.time &+ Self.frameTime
        guard entities[number].flags & Self.teamSlaveFlag == 0 else { return }
        let health = spawnInteger("health", default: "0")
        if health != 0 { entities[number].takesDamage = true }
        let isUsed = entities[number].targetName != nil || health != 0
        entities[number].think = isUsed ? .matchTeam : .spawnDoorTrigger
    }

    /// Makes a door's team shootable and puts a trigger around it, 120 units wider on its thinnest side
    /// (`Think_SpawnNewDoorTrigger`, `g_mover.c`).
    ///
    /// - Parameter number: The door that leads the team.
    /// - Throws: `EngineError` when there is no free entity or a part can't be linked.
    mutating func spawnDoorTrigger(_ number: Int) throws(EngineError) {
        var part: Int? = number
        while let current = part {
            entities[current].takesDamage = true
            part = entities[current].teamChain
        }
        var low = entities[number].shared.worldMinimums
        var high = entities[number].shared.worldMaximums
        part = entities[number].teamChain
        while let current = part {
            for corner in [entities[current].shared.worldMinimums, entities[current].shared.worldMaximums] {
                for axis in 0..<3 {
                    if corner[axis] < low[axis] { low[axis] = corner[axis] }
                    if corner[axis] > high[axis] { high[axis] = corner[axis] }
                }
            }
            part = entities[current].teamChain
        }
        var best = 0
        for axis in 1..<3 where high[axis] - low[axis] < high[best] - low[best] { best = axis }
        high[best] += 120
        low[best] -= 120
        let trigger = try spawn()
        entities[trigger].classname = "door_trigger"
        entities[trigger].shared.minimums = low
        entities[trigger].shared.maximums = high
        entities[trigger].parent = number
        entities[trigger].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[trigger].touch = .doorTrigger
        entities[trigger].count = Int32(best)
        try services.link(handle(of: trigger), in: &self)
        try matchTeam(number, to: entities[number].moverState, at: level.time)
    }

    /// Opens a door for a player who touches its trigger, or passes a spectator through the closed door
    /// (`Touch_DoorTrigger`, `g_mover.c`).
    ///
    /// - Parameters:
    ///   - number: The trigger.
    ///   - other: The entity touching it.
    /// - Throws: `EngineError` as the use and the teleport do.
    mutating func touchDoorTrigger(_ number: Int, by other: Int) throws(EngineError) {
        guard let door = entities[number].parent else { return }
        let state = entities[door].moverState
        if let client = entities[other].client, clients[client].session.team == Team.spectator.rawValue {
            if state != .movingToSecond && state != .atSecondPosition { try passSpectator(other, through: number) }
        } else if state != .movingToSecond {
            try useBinaryMover(door, activator: other)
        }
    }

    /// Teleports a spectator to the far side of a door's trigger along its thin axis, facing out
    /// (`Touch_DoorTriggerSpectator`, `g_mover.c`).
    ///
    /// - Parameters:
    ///   - other: The spectator.
    ///   - number: The trigger, whose count is its thin axis.
    /// - Throws: `EngineError` as ``teleport(_:to:facing:)`` does.
    private mutating func passSpectator(_ other: Int, through number: Int) throws(EngineError) {
        let axis = Int(entities[number].count)
        let low = entities[number].shared.worldMinimums
        let high = entities[number].shared.worldMaximums
        let position = entities[other].state.origin[axis]
        var origin = Vector3()
        var direction = Vector3()
        if abs(position - high[axis]) < abs(position - low[axis]) {
            origin[axis] = low[axis] - 10
            direction[axis] = -1
        } else {
            origin[axis] = high[axis] + 10
            direction[axis] = 1
        }
        for other in 0..<3 where other != axis { origin[other] = (low[other] + high[other]) * 0.5 }
        try teleport(other, to: origin, facing: GameMath.angles(of: direction))
    }

    /// Sets up a platform, which rests low and rises `height` when a player steps in its middle
    /// (`SP_func_plat`, `g_mover.c`).
    ///
    /// The height is the platform's own less `lip` by default. One used by a target name gets no trigger.
    ///
    /// - Parameter number: The platform.
    /// - Throws: `EngineError` when a sound or its shape can't be added or it can't be linked.
    mutating func spawnPlatform(_ number: Int) throws(EngineError) {
        let start = try soundIndex("sound/movers/plats/pt1_strt.wav")
        entities[number].soundFirstToSecond = start
        entities[number].soundSecondToFirst = start
        let end = try soundIndex("sound/movers/plats/pt1_end.wav")
        entities[number].soundAtFirstPosition = end
        entities[number].soundAtSecondPosition = end
        entities[number].state.angles = .zero
        entities[number].speed = spawnFloat("speed", default: "200")
        entities[number].damage = spawnInteger("dmg", default: "2")
        entities[number].wait = spawnFloat("wait", default: "1")
        let lip = spawnFloat("lip", default: "8")
        entities[number].wait = 1000
        try setMapModel(of: number)
        let heightKey = spawnString("height", default: "0")
        var height = QVMLibrary.float(from: heightKey.value ?? "")
        if !heightKey.isPresent {
            height = (entities[number].shared.maximums.z - entities[number].shared.minimums.z) - lip
        }
        entities[number].secondPosition = entities[number].state.origin
        entities[number].firstPosition = entities[number].secondPosition
        entities[number].firstPosition.z -= height
        try initialiseMover(number)
        entities[number].touch = .platform
        entities[number].blocked = .door
        entities[number].parent = number
        if entities[number].targetName == nil { try spawnPlatformTrigger(number) }
    }

    /// Spawns the trigger in the middle of a platform's low position, 33 units in from its sides and 8 above
    /// (`SpawnPlatTrigger`, `g_mover.c`).
    ///
    /// A platform too thin for that gets a trigger a unit wide through its middle.
    ///
    /// - Parameter number: The platform.
    /// - Throws: `EngineError` when there is no free entity or it can't be linked.
    private mutating func spawnPlatformTrigger(_ number: Int) throws(EngineError) {
        let trigger = try spawn()
        entities[trigger].classname = "plat_trigger"
        entities[trigger].touch = .platformCentre
        entities[trigger].shared.contents = Int32(bitPattern: ContentFlags.trigger.rawValue)
        entities[trigger].parent = number
        let base = entities[number].firstPosition
        let low = entities[number].shared.minimums
        let high = entities[number].shared.maximums
        var minimum = Vector3(base.x + low.x + 33, base.y + low.y + 33, base.z + low.z)
        var maximum = Vector3(base.x + high.x - 33, base.y + high.y - 33, base.z + high.z + 8)
        for axis in 0..<2 where maximum[axis] <= minimum[axis] {
            minimum[axis] = base[axis] + (low[axis] + high[axis]) * 0.5
            maximum[axis] = minimum[axis] + 1
        }
        entities[trigger].shared.minimums = minimum
        entities[trigger].shared.maximums = maximum
        try services.link(handle(of: trigger), in: &self)
    }

    /// Sets up a button, which slides along its angles when touched or shot, fires its targets, then returns
    /// (`SP_func_button`, `g_mover.c`).
    ///
    /// - Parameter number: The button.
    /// - Throws: `EngineError` when its sound or shape can't be added or it can't be linked.
    mutating func spawnButton(_ number: Int) throws(EngineError) {
        entities[number].soundFirstToSecond = try soundIndex("sound/movers/switches/butn2.wav")
        if entities[number].speed == 0 { entities[number].speed = 40 }
        if entities[number].wait == 0 { entities[number].wait = 1 }
        entities[number].wait *= 1000
        entities[number].firstPosition = entities[number].state.origin
        try setMapModel(of: number)
        let lip = spawnFloat("lip", default: "4")
        entities[number].secondPosition = slidPosition(of: number, lip: lip)
        if entities[number].health != 0 {
            entities[number].takesDamage = true
        } else {
            entities[number].touch = .button
        }
        try initialiseMover(number)
    }
}
