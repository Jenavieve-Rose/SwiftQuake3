// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Puts a mover in a state: resting at either end, or moving from one to the other starting at `time`
    /// (`SetMoverState`, `g_mover.c`).
    ///
    /// - Parameters:
    ///   - number: The mover.
    ///   - state: The state.
    ///   - time: When the state starts, in milliseconds.
    /// - Throws: `EngineError` when the mover can't be linked.
    mutating func setMoverState(of number: Int, to state: MoverState, at time: Int32) throws(EngineError) {
        var entity = entities[number]
        entity.moverState = state
        entity.state.position.time = time
        switch state {
        case .atFirstPosition, .atSecondPosition:
            entity.state.position.base = state == .atFirstPosition ? entity.firstPosition : entity.secondPosition
            entity.state.position.kind = TrajectoryKind.stationary.rawValue
        case .movingToSecond, .movingToFirst:
            let (start, end) =
                state == .movingToSecond
                ? (entity.firstPosition, entity.secondPosition) : (entity.secondPosition, entity.firstPosition)
            entity.state.position.base = start
            let scale = 1000 / Float(entity.state.position.duration)
            entity.state.position.delta = (end - start) * scale
            entity.state.position.kind = TrajectoryKind.linearStop.rawValue
        }
        entity.shared.origin = entity.state.position.position(at: level.time)
        entities[number] = entity
        try services.link(handle(of: number), in: &self)
    }

    /// Puts every part of a mover team in the same state, so they all move together (`MatchTeam`, `g_mover.c`).
    ///
    /// - Parameters:
    ///   - leader: The team's master.
    ///   - state: The state.
    ///   - time: When the state starts, in milliseconds.
    /// - Throws: `EngineError` when a part can't be linked.
    mutating func matchTeam(_ leader: Int, to state: MoverState, at time: Int32) throws(EngineError) {
        var part: Int? = leader
        while let current = part {
            try setMoverState(of: current, to: state, at: time)
            part = entities[current].teamChain
        }
    }

    /// Sends a mover back to its first position, with its sounds (`ReturnToPos1`, `g_mover.c`).
    ///
    /// - Parameter number: The mover.
    /// - Throws: `EngineError` when a part can't be linked.
    mutating func returnToFirstPosition(_ number: Int) throws(EngineError) {
        try matchTeam(number, to: .movingToFirst, at: level.time)
        entities[number].state.loopSound = entities[number].soundLoop
        let sound = entities[number].soundSecondToFirst
        if sound != 0 { addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: number) }
    }

    /// Stops a two-position mover at the end it reached: at the second it waits, fires its targets and goes
    /// back; at the first its area portal closes (`Reached_BinaryMover`, `g_mover.c`).
    ///
    /// - Parameter number: The mover.
    /// - Throws: `EngineError.drop` when it wasn't moving, and `EngineError` as the targets and the portal do.
    mutating func reachBinaryMover(_ number: Int) throws(EngineError) {
        entities[number].state.loopSound = entities[number].soundLoop
        switch entities[number].moverState {
        case .movingToSecond:
            try setMoverState(of: number, to: .atSecondPosition, at: level.time)
            let sound = entities[number].soundAtSecondPosition
            if sound != 0 { addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: number) }
            entities[number].think = .returnToFirstPosition
            entities[number].nextThink = time(afterMilliseconds: entities[number].wait)
            if entities[number].activator == nil { entities[number].activator = number }
            try useTargets(of: number, activator: entities[number].activator)
        case .movingToFirst:
            try setMoverState(of: number, to: .atFirstPosition, at: level.time)
            let sound = entities[number].soundAtFirstPosition
            if sound != 0 { addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: number) }
            if isOwnMaster(number) { try services.adjustPortal(of: handle(of: number), isOpen: false, in: &self) }
        default: throw .drop("Reached_BinaryMover: bad moverState")
        }
    }

    /// Returns `time` plus a wait kept in milliseconds as a `float`, as id's `level.time + wait` works it out.
    ///
    /// - Parameter milliseconds: The wait.
    /// - Returns: The time, in milliseconds.
    func time(afterMilliseconds milliseconds: Float) -> Int32 {
        Int32(truncating: Float(level.time) + milliseconds)
    }

    /// Returns `true` if a mover leads its team or has none, so that it owns the area portal; otherwise, `false`.
    ///
    /// - Parameter number: The mover.
    /// - Returns: Whether it is its team's master.
    private func isOwnMaster(_ number: Int) -> Bool {
        entities[number].teamMaster == nil || entities[number].teamMaster == number
    }

    /// Starts a two-position mover's team moving, or turns it back, or keeps it open longer (`Use_BinaryMover`,
    /// `g_mover.c`).
    ///
    /// A team's slave passes the use to its master. A mover turned back mid-way takes as long to return as it
    /// had moved.
    ///
    /// - Parameters:
    ///   - number: The mover.
    ///   - activator: The entity that set it off, which its targets are told of.
    /// - Throws: `EngineError` as moving and the portal do.
    mutating func useBinaryMover(_ number: Int, activator: Int?) throws(EngineError) {
        if entities[number].flags & Self.teamSlaveFlag != 0, let master = entities[number].teamMaster {
            return try useBinaryMover(master, activator: activator)
        }
        entities[number].activator = activator
        let sounds = (entities[number].soundFirstToSecond, entities[number].soundSecondToFirst)
        switch entities[number].moverState {
        case .atFirstPosition:
            try matchTeam(number, to: .movingToSecond, at: level.time &+ 50)
            if sounds.0 != 0 { addEvent(EntityEvent.generalSound.rawValue, parameter: sounds.0, to: number) }
            entities[number].state.loopSound = entities[number].soundLoop
            if isOwnMaster(number) { try services.adjustPortal(of: handle(of: number), isOpen: true, in: &self) }
        case .atSecondPosition:
            entities[number].nextThink = time(afterMilliseconds: entities[number].wait)
        case .movingToFirst, .movingToSecond:
            let total = entities[number].state.position.duration
            let partial = min(level.time &- entities[number].state.position.time, total)
            let reverse: MoverState = entities[number].moverState == .movingToFirst ? .movingToSecond : .movingToFirst
            try matchTeam(number, to: reverse, at: level.time &- (total &- partial))
            let sound = reverse == .movingToSecond ? sounds.0 : sounds.1
            if sound != 0 { addEvent(EntityEvent.generalSound.rawValue, parameter: sound, to: number) }
        }
    }

    /// Makes an entity a two-position mover resting at its first position, with its `model2`, looping `noise`
    /// and constant light (`InitMover`, `g_mover.c`).
    ///
    /// The first and second positions and the speed must be set first: the move takes the distance over the
    /// speed, 100 units a second by default.
    ///
    /// - Parameter number: The mover.
    /// - Throws: `EngineError` when a model or sound can't be added or the mover can't be linked.
    mutating func initialiseMover(_ number: Int) throws(EngineError) {
        if let model2 = entities[number].model2 { entities[number].state.modelIndex2 = try modelIndex(model2) }
        let noise = spawnString("noise", default: "100")
        if noise.isPresent { entities[number].state.loopSound = try soundIndex(noise.value ?? "") }
        let light = spawnString("light", default: "100")
        let color = spawnString("color", default: "1 1 1")
        if light.isPresent || color.isPresent {
            let parts = QVMLibrary.floats(from: color.value ?? "", count: 3)
            func channel(_ value: Float) -> Int32 { min(Int32(truncating: value), 255) }
            let red = channel(parts[0] * 255)
            let green = channel(parts[1] * 255)
            let blue = channel(parts[2] * 255)
            let intensity = channel(QVMLibrary.float(from: light.value ?? "") / 4)
            entities[number].state.constantLight = red | green << 8 | blue << 16 | intensity << 24
        }
        entities[number].use = .binaryMover
        entities[number].reached = .binaryMover
        entities[number].moverState = .atFirstPosition
        entities[number].shared.serverFlags = .useCurrentOrigin
        entities[number].state.entityType = EntityType.mover.rawValue
        entities[number].shared.origin = entities[number].firstPosition
        try services.link(handle(of: number), in: &self)
        entities[number].state.position.kind = TrajectoryKind.stationary.rawValue
        entities[number].state.position.base = entities[number].firstPosition
        let move = entities[number].secondPosition - entities[number].firstPosition
        let distance = move.length
        if entities[number].speed == 0 { entities[number].speed = 100 }
        entities[number].state.position.delta = move * entities[number].speed
        let duration = Int32(truncating: distance * 1000 / entities[number].speed)
        entities[number].state.position.duration = max(duration, 1)
    }

    /// Clears what blocks a door or platform: an item pops away, a player is hurt by `dmg`, and the mover turns
    /// back unless it is a crusher (`Blocked_Door`, `g_mover.c`).
    ///
    /// - Parameters:
    ///   - number: The mover.
    ///   - other: The entity in the way, or `nil` when none was named.
    /// - Throws: `EngineError` as the effect, the damage, the use and a flag's return do.
    mutating func blockDoor(_ number: Int, by other: Int?) throws(EngineError) {
        guard let other else { return }
        if entities[other].client == nil {
            if entities[other].state.entityType == EntityType.item.rawValue, let item = entities[other].item,
                GameItem.all[item].kind == .team
            {
                return try returnDroppedFlag(other)
            }
            _ = try spawnTemporaryEntity(at: entities[other].state.origin, event: .itemPop)
            return try freeEntity(other)
        }
        if entities[number].damage != 0 {
            try damage(other, inflictor: number, attacker: number, amount: entities[number].damage, method: .crush)
        }
        if entities[number].spawnFlags & 4 != 0 { return }
        try useBinaryMover(number, activator: other)
    }
}
