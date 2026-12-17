// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotOnMover`, `MoverDown`, `MoverBottomCenter`, `BotFuncBobStartEnd`,
// `BotOnTopOfEntity`)

import Quake3Foundation

extension BotLibrary {
    /// Returns the origin of the mover a reachability rides, printing id's message when no entity has its model.
    ///
    /// - Parameters:
    ///   - reachability: An elevator or bobbing reachability, whose face number holds the model.
    ///   - name: The text before "no entity with model", which only `BotFuncBobStartEnd` gives.
    ///   - world: The world, for messages.
    /// - Returns: The model's number and the mover's origin, `nil` when there is no such mover.
    func moverOrigin(of reachability: AASReachability, prefix name: String = "", world: some BotLibraryImport)
        -> (model: Int32, origin: Vector3?)
    {
        let model = reachability.face & 0xFFFF
        let origin = navigation.originOfMover(withModel: model)
        if origin == nil { world.print(.message, "\(name)no entity with model \(model)\n") }
        return (model, origin)
    }

    /// Returns `true` if a bot stands on the mover a reachability rides; otherwise, `false` (`BotOnMover`).
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - entity: The bot's entity, which the trace ignores.
    ///   - reachability: The elevator or bobbing reachability.
    ///   - world: The world, for traces.
    /// - Returns: Whether the bot is on the mover.
    func isOnMover(_ origin: Vector3, entity: Int32, _ reachability: AASReachability, world: some BotLibraryImport)
        -> Bool
    {
        let model = reachability.face & 0xFFFF
        let bounds = world.modelBounds(model: model, angles: .zero)
        guard let moverOrigin = moverOrigin(of: reachability, world: world).origin else { return false }
        for axis in 0..<2 {
            if origin[axis] > moverOrigin[axis] + bounds.maxs[axis] + 16 { return false }
            if origin[axis] < moverOrigin[axis] + bounds.mins[axis] - 16 { return false }
        }
        let trace = world.trace(
            from: origin + Vector3(0, 0, 24), mins: Vector3(-16, -16, -8), maxs: Vector3(16, 16, 8),
            to: origin - Vector3(0, 0, 48), passEntity: entity, contentMask: Self.playerSolid)
        guard !trace.startSolid, !trace.allSolid, trace.entity != Self.noEntity else { return false }
        return navigation.entityModelNumber(trace.entity, engine: world) == model
    }

    /// Returns `true` if a reachability's mover is below its start, so the elevator is down; otherwise, `false`
    /// (`MoverDown`).
    ///
    /// - Parameters:
    ///   - reachability: The elevator reachability.
    ///   - world: The world, for models.
    /// - Returns: Whether the mover is down.
    func isMoverDown(_ reachability: AASReachability, world: some BotLibraryImport) -> Bool {
        let bounds = world.modelBounds(model: reachability.face & 0xFFFF, angles: .zero)
        guard let origin = moverOrigin(of: reachability, world: world).origin else { return false }
        return origin.z + bounds.maxs.z < reachability.start.z
    }

    /// Returns the middle of a reachability's mover at the height of the reachability's start
    /// (`MoverBottomCenter`).
    ///
    /// - Parameters:
    ///   - reachability: The elevator or bobbing reachability.
    ///   - world: The world, for models.
    /// - Returns: The point.
    func moverBottomCenter(_ reachability: AASReachability, world: some BotLibraryImport) -> Vector3 {
        let bounds = world.modelBounds(model: reachability.face & 0xFFFF, angles: .zero)
        let origin = moverOrigin(of: reachability, world: world).origin ?? bounds.origin
        var center = origin + (bounds.mins + bounds.maxs) * 0.5
        center.z = reachability.start.z
        return center
    }

    /// Returns where a bobbing platform's swing starts and ends and where its middle is now
    /// (`BotFuncBobStartEnd`).
    ///
    /// The reachability packs the platform's spawn flags in the face number's high half and the two ends of the
    /// swing, signed 16-bit numbers along the swing's axis, in the edge number.
    ///
    /// - Parameters:
    ///   - reachability: The bobbing reachability.
    ///   - world: The world, for models and messages.
    /// - Returns: The start, the end and the platform's middle; zeros when no entity has the model.
    func bobbingEnds(_ reachability: AASReachability, world: some BotLibraryImport)
        -> (start: Vector3, end: Vector3, origin: Vector3)
    {
        guard var origin = moverOrigin(of: reachability, prefix: "BotFuncBobStartEnd: ", world: world).origin else {
            return (.zero, .zero, .zero)
        }
        let bounds = world.modelBounds(model: reachability.face & 0xFFFF, angles: .zero)
        let middle = (bounds.mins + bounds.maxs) * 0.5
        var (start, end) = (middle, middle)
        let flags = reachability.face >> 16
        let first = Float(Int16(truncatingIfNeeded: reachability.edge >> 16))
        let second = Float(Int16(truncatingIfNeeded: reachability.edge & 0xFFFF))
        let axis = flags & 1 != 0 ? 0 : flags & 2 != 0 ? 1 : 2
        start[axis] = first
        end[axis] = second
        for other in 0..<3 { origin[other] = other == axis ? origin[other] + middle[other] : middle[other] }
        return (start, end, origin)
    }

    /// Returns the entity a bot stands on, other than the world (`BotOnTopOfEntity`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - world: The world, for traces.
    /// - Returns: The entity, or -1 for none.
    func entityUnderBot(_ state: BotMoveState, world: some BotLibraryImport) -> Int32 {
        let box = navigation.presenceBoundingBox(AASPresence(rawValue: state.presence), engine: world)
        let trace = world.trace(
            from: state.origin, mins: box.mins, maxs: box.maxs, to: state.origin + Vector3(0, 0, -3),
            passEntity: state.entity, contentMask: Self.playerSolid)
        guard !trace.startSolid, trace.entity != Self.worldEntity, trace.entity != Self.noEntity else { return -1 }
        return trace.entity
    }
}
