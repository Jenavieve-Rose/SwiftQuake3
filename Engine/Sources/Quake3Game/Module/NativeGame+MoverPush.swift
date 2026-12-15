// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// Where an entity a mover pushed was before the push, so that a blocked move can put it back (`pushed_t`,
/// `g_mover.c`).
///
/// ``NativeGame/runMoverTeam(_:)`` keeps a list of them for the whole team's move; each successful push adds one,
/// and a blocked one puts every entity on the list back, the last first.
///
/// ```swift
/// var pushed: [PushedEntity] = []
/// let obstacle = try pushEntities(by: part, move: move, turn: turn, pushed: &pushed)
/// ```
struct PushedEntity {
    /// The entity's number.
    let number: Int

    /// Its origin: its player's origin for a player, otherwise its trajectory's base.
    let origin: Vector3

    /// Its angular trajectory's base.
    let angles: Vector3

    /// Its player's yaw offset, in 16-bit steps; 0 for an entity that isn't a player.
    let deltaYaw: Int32
}

extension NativeGame {
    /// The size of id's list of pushed entities (`MAX_GENTITIES`, `q_shared.h`).
    static let pushedLimit = 1024

    /// Returns the entity an entity is stuck in where it stands, or `nil` when it is free
    /// (`G_TestEntityPosition`, `g_mover.c`).
    ///
    /// - Parameter number: The entity, tested with its clip mask, or `MASK_SOLID` when it has none.
    /// - Returns: The entity it starts in, the world included.
    /// - Throws: `EngineError` when the trace fails.
    mutating func stuckEntity(_ number: Int) throws(EngineError) -> Int32? {
        let entity = entities[number]
        let mask = entity.clipMask != 0 ? ContentFlags(rawValue: UInt32(bitPattern: entity.clipMask)) : .solid
        let origin = entity.client.map { clients[$0].playerState.origin } ?? entity.state.position.base
        let box = Bounds(minimum: entity.shared.minimums, maximum: entity.shared.maximums)
        let query = TraceQuery(start: origin, end: origin, box: box, mask: mask)
        let trace = try services.trace(query, passing: entity.state.number, in: &self)
        return trace.result.startsInSolid ? trace.entityNumber : nil
    }

    /// Moves and turns an entity with a pusher, keeping it where it was when the new place is blocked
    /// (`G_TryPushingEntity`, `g_mover.c`).
    ///
    /// The entity turns about the pusher's origin by `turn`. One that is stuck after the push is put back; if it
    /// is free there, it leaves the ground and the push counts as done.
    ///
    /// - Parameters:
    ///   - number: The entity pushed.
    ///   - pusher: The mover.
    ///   - move: How far the mover moved.
    ///   - turn: How far it turned, in degrees.
    ///   - pushed: The entities pushed so far in this move, to which this one is added.
    /// - Returns: `true` if the entity moved or could stay; otherwise, `false`.
    /// - Throws: `EngineError.drop` when the list is full, and `EngineError` when a trace or link fails.
    mutating func tryPushing(
        _ number: Int, by pusher: Int, move: Vector3, turn: Vector3, pushed: inout [PushedEntity]
    ) throws(EngineError) -> Bool {
        let pusherNumber = entities[pusher].state.number
        if entities[pusher].state.entityFlags & EntityFlags.moverStopped.rawValue != 0
            && entities[number].state.groundEntity != pusherNumber
        {
            return false
        }
        if pushed.count > Self.pushedLimit { throw .drop("pushed_p > &pushed[MAX_GENTITIES]") }
        let client = entities[number].client
        pushed.append(
            PushedEntity(
                number: number,
                origin: client.map { clients[$0].playerState.origin } ?? entities[number].state.position.base,
                angles: entities[number].state.rotation.base,
                deltaYaw: client.map { clients[$0].playerState.deltaAngles.y } ?? 0))
        let start = client.map { clients[$0].playerState.origin } ?? entities[number].state.position.base
        let turnMove = Self.turnMove(of: start, about: entities[pusher].shared.origin, by: turn)
        entities[number].state.position.base += move
        entities[number].state.position.base += turnMove
        if let client {
            clients[client].playerState.origin += move
            clients[client].playerState.origin += turnMove
            clients[client].playerState.deltaAngles.y &+= GameMath.angleToShort(turn.y)
        }
        if entities[number].state.groundEntity != pusherNumber { entities[number].state.groundEntity = -1 }
        if try stuckEntity(number) == nil {
            entities[number].shared.origin =
                client.map { clients[$0].playerState.origin } ?? entities[number].state.position.base
            try services.link(handle(of: number), in: &self)
            return true
        }
        guard let last = pushed.last else { return false }
        entities[number].state.position.base = last.origin
        if let client { clients[client].playerState.origin = last.origin }
        entities[number].state.rotation.base = last.angles
        if try stuckEntity(number) == nil {
            entities[number].state.groundEntity = -1
            pushed.removeLast()
            return true
        }
        return false
    }

    /// Moves a mover, and pushes the items, players and physics objects in its way; returns what blocked it
    /// (`G_MoverPush`, `g_mover.c`).
    ///
    /// A blocked move puts back everything pushed in the team's move so far. A bobbing or swinging mover can't
    /// be blocked: it crushes what is in its way.
    ///
    /// - Parameters:
    ///   - pusher: The mover.
    ///   - move: How far it moves.
    ///   - turn: How far it turns, in degrees.
    ///   - pushed: The entities pushed so far in the team's move.
    /// - Returns: The entity that blocked it, or `nil` when it moved.
    /// - Throws: `EngineError` when the server can't list, trace or link entities, or as the damage does.
    mutating func pushEntities(
        by pusher: Int, move: Vector3, turn: Vector3, pushed: inout [PushedEntity]
    ) throws(EngineError) -> Int? {
        let (reach, total) = Self.pushBounds(of: entities[pusher].shared, move: move, turn: turn)
        try services.unlink(handle(of: pusher), in: &self)
        let listed = try services.entities(in: total, limit: Self.pushedLimit, in: &self)
        entities[pusher].shared.origin += move
        entities[pusher].shared.angles += turn
        try services.link(handle(of: pusher), in: &self)
        for check in listed {
            let entity = entities[check]
            let type = entity.state.entityType
            guard type == EntityType.item.rawValue || type == EntityType.player.rawValue || entity.isPhysicsObject
            else { continue }
            if entity.state.groundEntity != entities[pusher].state.number {
                let low = entity.shared.worldMinimums
                let high = entity.shared.worldMaximums
                if (0..<3).contains(where: { low[$0] >= reach.maximum[$0] || high[$0] <= reach.minimum[$0] }) {
                    continue
                }
                if try stuckEntity(check) == nil { continue }
            }
            if try tryPushing(check, by: pusher, move: move, turn: turn, pushed: &pushed) { continue }
            let sine = TrajectoryKind.sine.rawValue
            if entities[pusher].state.position.kind == sine || entities[pusher].state.rotation.kind == sine {
                try damage(check, inflictor: pusher, attacker: pusher, amount: 99999, method: .crush)
                continue
            }
            try putBack(pushed)
            return check
        }
        return nil
    }

    /// Returns where a mover's move reaches, and the box that holds the mover before and after it (the bounds
    /// at the start of `G_MoverPush`).
    ///
    /// A mover that is turned or turning reaches a cube around its origin, as wide as its radius each way.
    ///
    /// - Parameters:
    ///   - shared: The mover's shared part, before the move.
    ///   - move: How far it moves.
    ///   - turn: How far it turns, in degrees.
    /// - Returns: The space the mover takes after the move, and the space it sweeps.
    private static func pushBounds(
        of shared: SharedEntity, move: Vector3, turn: Vector3
    ) -> (reach: Bounds, total: Bounds) {
        if shared.angles != .zero || turn != .zero {
            let radius = Bounds(minimum: shared.minimums, maximum: shared.maximums).radius
            var minimum = Vector3()
            var maximum = Vector3()
            for axis in 0..<3 {
                minimum[axis] = shared.origin[axis] + move[axis] - radius
                maximum[axis] = shared.origin[axis] + move[axis] + radius
            }
            return (
                Bounds(minimum: minimum, maximum: maximum), Bounds(minimum: minimum - move, maximum: maximum - move)
            )
        }
        var total = Bounds(minimum: shared.worldMinimums, maximum: shared.worldMaximums)
        for axis in 0..<3 {
            if move[axis] > 0 {
                total.maximum[axis] += move[axis]
            } else {
                total.minimum[axis] += move[axis]
            }
        }
        return (Bounds(minimum: shared.worldMinimums + move, maximum: shared.worldMaximums + move), total)
    }

    /// Puts every entity pushed in a blocked move back where it was, last pushed first (the end of
    /// `G_MoverPush`).
    ///
    /// - Parameter pushed: The entities pushed, with where they were.
    /// - Throws: `EngineError` when the server can't link an entity.
    private mutating func putBack(_ pushed: [PushedEntity]) throws(EngineError) {
        for record in pushed.reversed() {
            entities[record.number].state.position.base = record.origin
            entities[record.number].state.rotation.base = record.angles
            if let client = entities[record.number].client {
                clients[client].playerState.deltaAngles.y = record.deltaYaw
                clients[client].playerState.origin = record.origin
            }
            try services.link(handle(of: record.number), in: &self)
        }
    }

    /// Returns how far a point moves when it turns about an origin (the matrix in `G_TryPushingEntity`).
    ///
    /// id builds a matrix from the turn and transposes it: its rows are forward, left and up's components.
    ///
    /// - Parameters:
    ///   - start: The point.
    ///   - origin: The point it turns about, the mover's origin.
    ///   - turn: The turn, in degrees.
    /// - Returns: The point's move.
    private static func turnMove(of start: Vector3, about origin: Vector3, by turn: Vector3) -> Vector3 {
        let axes = GameMath.directions(of: turn)
        let left = -axes.right
        let relative = start - origin
        let turned = Vector3(
            axes.forward.x * relative.x + left.x * relative.y + axes.up.x * relative.z,
            axes.forward.y * relative.x + left.y * relative.y + axes.up.y * relative.z,
            axes.forward.z * relative.x + left.z * relative.y + axes.up.z * relative.z)
        return turned - relative
    }

    /// Moves a mover and the rest of its team along their trajectories to the level's time; a blocked move holds
    /// the whole team back a frame (`G_MoverTeam`, `g_mover.c`).
    ///
    /// Parts that reach the end of a stopping move then run their reached functions.
    ///
    /// - Parameter number: The team's master.
    /// - Throws: `EngineError` as pushing, blocking and reaching do.
    mutating func runMoverTeam(_ number: Int) throws(EngineError) {
        var pushed: [PushedEntity] = []
        var obstacle: Int?
        var blockedPart: Int?
        var part: Int? = number
        while let current = part {
            let origin = entities[current].state.position.position(at: level.time)
            let angles = entities[current].state.rotation.position(at: level.time)
            let move = origin - entities[current].shared.origin
            let turn = angles - entities[current].shared.angles
            obstacle = try pushEntities(by: current, move: move, turn: turn, pushed: &pushed)
            if obstacle != nil {
                blockedPart = current
                break
            }
            part = entities[current].teamChain
        }
        if blockedPart != nil {
            var member: Int? = number
            let elapsed = level.time &- level.previousTime
            while let current = member {
                entities[current].state.position.time &+= elapsed
                entities[current].state.rotation.time &+= elapsed
                entities[current].shared.origin = entities[current].state.position.position(at: level.time)
                entities[current].shared.angles = entities[current].state.rotation.position(at: level.time)
                try services.link(handle(of: current), in: &self)
                member = entities[current].teamChain
            }
            if let blocked = entities[number].blocked { try run(blocked, of: number, by: obstacle) }
            return
        }
        part = number
        while let current = part {
            let position = entities[current].state.position
            if position.kind == TrajectoryKind.linearStop.rawValue && level.time >= position.time &+ position.duration,
                let reached = entities[current].reached
            {
                try run(reached, of: current)
            }
            part = entities[current].teamChain
        }
    }

    /// Moves a mover's team when it is moving, then runs its think (`G_RunMover`, `g_mover.c`).
    ///
    /// A team's slaves move with its master, so they do nothing here.
    ///
    /// - Parameter number: The mover.
    /// - Throws: `EngineError` as moving and thinking do.
    mutating func runMover(_ number: Int) throws(EngineError) {
        guard entities[number].flags & Self.teamSlaveFlag == 0 else { return }
        let stationary = TrajectoryKind.stationary.rawValue
        if entities[number].state.position.kind != stationary || entities[number].state.rotation.kind != stationary {
            try runMoverTeam(number)
        }
        try runThink(number)
    }
}
