// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Works out the local player's state for this frame: replayed from the latest snapshot through the user's
    /// commands, or, for a demo, a followed player or no prediction, between snapshots
    /// (`CG_PredictPlayerState`, `cg_predict.c`).
    ///
    /// A difference between the last prediction and this one becomes ``ClientGameView/predictedError``, which
    /// the view decays over `cg_errorDecay` milliseconds.
    ///
    /// - Throws: `EngineError` when a command can't be read or a trace fails.
    mutating func predictPlayerState() throws(EngineError) {
        guard let snapshot = view.snapshot else { return }
        view.isHyperspace = false
        if !view.isPredictedPlayerStateValid {
            view.isPredictedPlayerStateValid = true
            view.predictedPlayerState = snapshot.player
        }
        if view.isDemoPlayback || snapshot.player.flags.contains(.follow) {
            try interpolatePlayerState(grabbingAngles: false)
            return
        }
        if variable(.noPrediction).integer != 0 || variable(.synchronousClients).integer != 0 {
            try interpolatePlayerState(grabbingAngles: true)
            return
        }
        var mask = ContentFlags.playerSolid
        if view.predictedPlayerState.movementType == MovementType.dead.rawValue { mask.remove(.body) }
        if snapshot.player[.team] == Team.spectator.rawValue { mask.remove(.body) }
        let noFootsteps = level.deathmatchFlags & Self.noFootstepsFlag > 0
        let oldPlayerState = view.predictedPlayerState
        let current = services.currentCommandNumber()
        let oldest = try services.userCommand(current - Self.commandBackup + 1) ?? UserCommand()
        if oldest.serverTime > snapshot.player.commandTime && oldest.serverTime < view.time {
            if variable(.showMisses).integer != 0 { print("exceeded PACKET_BACKUP on commands\n") }
            return
        }
        let latest = try services.userCommand(current) ?? UserCommand()
        if let next = view.nextSnapshot, !view.isNextFrameTeleport, !view.isThisFrameTeleport {
            view.predictedPlayerState = next.player
            view.physicsTime = next.serverTime
        } else {
            view.predictedPlayerState = snapshot.player
            view.physicsTime = snapshot.serverTime
        }
        let step = variable(.movementStep).integer
        if step < 8 {
            try services.setVariable("pmove_msec", to: "8")
        } else if step > 33 {
            try services.setVariable("pmove_msec", to: "33")
        }
        let isFixed = variable(.fixedMovement).integer != 0
        var moved = false
        for number in (current - Self.commandBackup + 1)...current {
            if let command = try services.userCommand(number) { predictionCommand = command }
            if isFixed { view.predictedPlayerState.updateViewAngles(from: predictionCommand) }
            if predictionCommand.serverTime <= view.predictedPlayerState.commandTime { continue }
            if predictionCommand.serverTime > latest.serverTime { continue }
            if view.predictedPlayerState.commandTime == oldPlayerState.commandTime {
                recordPredictionError(from: oldPlayerState)
            }
            if isFixed {
                predictionCommand.serverTime = ((predictionCommand.serverTime + step - 1) / step) * step
            }
            var move = PlayerMove(player: view.predictedPlayerState, command: predictionCommand)
            move.traceMask = mask
            move.noFootsteps = noFootsteps
            move.isFixed = isFixed
            move.fixedMilliseconds = step
            try run(&move)
            view.predictedPlayerState = move.player
            predictionCommand = move.command
            predictionBox = move.box
            moved = true
            try touchTriggerPrediction()
        }
        if variable(.showMisses).integer > 1 {
            print("[%i : %i] ", .integer(predictionCommand.serverTime), .integer(view.time))
        }
        if !moved {
            if variable(.showMisses).integer != 0 { print("not moved\n") }
            return
        }
        view.predictedPlayerState.origin = adjustedForMover(
            view.predictedPlayerState.origin, mover: view.predictedPlayerState.groundEntity, from: view.physicsTime,
            to: view.time)
        if variable(.showMisses).integer != 0,
            view.predictedPlayerState.eventSequence > oldPlayerState.eventSequence + GameRules.playerEventCount
        {
            print("WARNING: dropped event\n")
        }
        try transitionPlayerState(view.predictedPlayerState, from: oldPlayerState)
        if variable(.showMisses).integer != 0, view.eventSequence > view.predictedPlayerState.eventSequence {
            print("WARNING: double event\n")
            view.eventSequence = view.predictedPlayerState.eventSequence
        }
    }

    /// Records how far the new prediction's start is from where the last prediction put the player, unless
    /// this frame teleports.
    ///
    /// - Parameter oldPlayerState: The last prediction.
    private mutating func recordPredictionError(from oldPlayerState: PlayerState) {
        let showMisses = variable(.showMisses).integer != 0
        if view.isThisFrameTeleport {
            view.predictedError = .zero
            if showMisses { print("PredictionTeleport\n") }
            view.isThisFrameTeleport = false
            return
        }
        let adjusted = adjustedForMover(
            view.predictedPlayerState.origin, mover: view.predictedPlayerState.groundEntity, from: view.physicsTime,
            to: view.oldTime)
        if showMisses, oldPlayerState.origin != adjusted { print("prediction error\n") }
        let delta = oldPlayerState.origin - adjusted
        let length = delta.length
        guard length > 0.1 else { return }
        if showMisses { print("Prediction miss: %f\n", .float(length)) }
        let decay = variable(.errorDecay)
        if decay.integer != 0 {
            let elapsed = view.time - view.predictedErrorTime
            var fraction = (decay.value - Float(elapsed)) / decay.value
            if fraction < 0 { fraction = 0 }
            if fraction > 0 && showMisses { print("Double prediction decay: %f\n", .float(fraction)) }
            view.predictedError *= fraction
        } else {
            view.predictedError = .zero
        }
        view.predictedError = delta + view.predictedError
        view.predictedErrorTime = view.oldTime
    }

    /// Sets the local player's state between the two snapshots, optionally turned by the latest command
    /// (`CG_InterpolatePlayerState`, `cg_predict.c`).
    ///
    /// - Parameter grabbingAngles: Whether the view's angles come from the latest command rather than the
    ///   snapshots.
    /// - Throws: `EngineError` when the command can't be read.
    private mutating func interpolatePlayerState(grabbingAngles: Bool) throws(EngineError) {
        guard let previous = view.snapshot else { return }
        var state = previous.player
        if grabbingAngles {
            let command = try services.userCommand(services.currentCommandNumber()) ?? UserCommand()
            state.updateViewAngles(from: command)
        }
        defer { view.predictedPlayerState = state }
        if view.isNextFrameTeleport { return }
        guard let next = view.nextSnapshot, next.serverTime > previous.serverTime else { return }
        let fraction = Float(view.time - previous.serverTime) / Float(next.serverTime - previous.serverTime)
        var cycle = next.player.bobCycle
        if cycle < previous.player.bobCycle { cycle += 256 }
        state.bobCycle = Int32(
            truncating: Float(previous.player.bobCycle) + fraction * Float(cycle - previous.player.bobCycle))
        for axis in 0..<3 {
            state.origin[axis] =
                previous.player.origin[axis] + fraction * (next.player.origin[axis] - previous.player.origin[axis])
            if !grabbingAngles {
                state.viewAngles[axis] = ClientMath.lerpAngle(
                    from: previous.player.viewAngles[axis], to: next.player.viewAngles[axis], fraction: fraction)
            }
            state.velocity[axis] =
                previous.player.velocity[axis]
                + fraction * (next.player.velocity[axis] - previous.player.velocity[axis])
        }
    }

    /// Picks up items and touches teleporters and jump pads where the predicted player is
    /// (`CG_TouchTriggerPrediction`, `cg_predict.c`).
    ///
    /// - Throws: `EngineError` when a trace fails.
    private mutating func touchTriggerPrediction() throws(EngineError) {
        let player = view.predictedPlayerState
        if player[.health] <= 0 { return }
        let isSpectator = player.movementType == MovementType.spectator.rawValue
        if player.movementType != MovementType.normal.rawValue && !isSpectator { return }
        for index in triggerEntities {
            let state = entities[index].currentState
            if state.entityType == EntityType.item.rawValue && !isSpectator {
                touchItem(index)
                continue
            }
            if state.solid != Self.brushModelSolid { continue }
            let model = try services.inlineModel(state.modelIndex)
            if model == 0 { continue }
            let origin = view.predictedPlayerState.origin
            let trace = try services.trace(
                from: origin, to: origin, box: predictionBox, model: model, mask: ContentFlags(rawValue: 0xffff_ffff),
                placement: nil)
            if !trace.startsInSolid { continue }
            if state.entityType == EntityType.teleportTrigger.rawValue {
                view.isHyperspace = true
            } else if state.entityType == EntityType.pushTrigger.rawValue {
                view.predictedPlayerState.touchJumpPad(state)
            }
        }
        if view.predictedPlayerState.jumpPadFrame != view.predictedPlayerState.movementFrameCount {
            view.predictedPlayerState.jumpPadFrame = 0
            view.predictedPlayerState.jumpPadEntity = 0
        }
    }

    /// Predicts picking up an item the player touches, hiding it until the server answers (`CG_TouchItem`).
    ///
    /// - Parameter index: The item's slot in ``entities``.
    private mutating func touchItem(_ index: Int) {
        if variable(.predictItems).integer == 0 { return }
        let state = entities[index].currentState
        let player = view.predictedPlayerState
        if !GameItem.isTouched(by: player, entity: state, at: view.time) { return }
        if entities[index].miscTime == view.time { return }
        if !GameItem.canBeGrabbed(state, by: player, in: level.gameType) { return }
        guard GameItem.all.indices.contains(Int(state.modelIndex)) else { return }
        let item = GameItem.all[Int(state.modelIndex)]
        if level.gameType == GameType.captureTheFlag.rawValue {
            if player[.team] == Team.red.rawValue && item.tag == Int32(Powerup.redFlag.rawValue) { return }
            if player[.team] == Team.blue.rawValue && item.tag == Int32(Powerup.blueFlag.rawValue) { return }
        }
        view.predictedPlayerState.addPredictableEvent(.itemPickup, parameter: state.modelIndex)
        entities[index].currentState.entityFlags |= EntityFlags.hidden.rawValue
        entities[index].miscTime = view.time
        if item.kind == .weapon {
            view.predictedPlayerState[.weapons] |= 1 << item.tag
            if view.predictedPlayerState[ammunitionFor: item.tag] == 0 {
                view.predictedPlayerState[ammunitionFor: item.tag] = 1
            }
        }
    }

    /// The number of user commands the client keeps (`CMD_BACKUP`).
    static let commandBackup: Int32 = 64

    /// The `dmflags` bit that silences footsteps (`DF_NO_FOOTSTEPS`).
    static let noFootstepsFlag: Int32 = 32
}
