// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The flag that makes a bot's next command a gesture (`FL_FORCE_GESTURE`, `g_local.h`).
    static let forceGestureFlag: Int32 = 0x8000

    /// The `dmflags` bit that turns falling damage off (`DF_NO_FALLING`, `bg_public.h`).
    static let noFallingFlag: Int32 = 8

    /// The `dmflags` bit that turns footsteps off (`DF_NO_FOOTSTEPS`, `bg_public.h`).
    static let noFootstepsFlag: Int32 = 32

    /// The awards a player shows until its reward time passes.
    static let awards: EntityFlags = [
        .impressiveAward, .excellentAward, .gauntletAward, .assistAward, .defendAward, .captureAward,
    ]

    /// Takes a client's newest command and, unless the server runs clients in step with its frames, moves the
    /// client through it (`ClientThink`, `g_active.c`).
    ///
    /// ```swift
    /// try game.thinkClient(0)
    /// ```
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``runClientThink(_:)`` does.
    mutating func thinkClient(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        clients[client].persistent.command = try services.userCommand(of: number)
        clients[client].lastCommandTime = level.time
        if !entities[number].shared.serverFlags.contains(.bot) && variable(.synchronousClients).integer == 0 {
            try runClientThink(number)
        }
    }

    /// Moves a bot, or any client when the server runs clients in step with its frames, once a frame
    /// (`G_RunClient`, `g_active.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``runClientThink(_:)`` does.
    mutating func runClient(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if !entities[number].shared.serverFlags.contains(.bot) && variable(.synchronousClients).integer == 0 {
            return
        }
        clients[client].persistent.command.serverTime = level.time
        try runClientThink(number)
    }

    /// Moves a connected client through its command and runs what follows from it: events, triggers, touches,
    /// respawning and the once-a-second timers (`ClientThink_real`, `g_active.c`).
    ///
    /// The command's time is kept within 200 milliseconds ahead and a second behind the level, and a move
    /// covers at most 200 milliseconds. In the intermission a client only says whether it is ready; a
    /// spectator flies freely or follows.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module or a move's events, touches or shots fail.
    mutating func runClientThink(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client, clients[client].persistent.connection == .connected else {
            return
        }
        var command = clients[client].persistent.command
        command.serverTime = min(max(command.serverTime, level.time &- 1000), level.time &+ 200)
        clients[client].persistent.command = command
        let milliseconds = min(command.serverTime &- clients[client].playerState.commandTime, 200)
        if milliseconds < 1 && clients[client].session.spectatorState != SpectatorState.following.rawValue {
            return
        }
        try clampMoveMilliseconds()
        let moveStep = variable(.moveMilliseconds).integer
        let isFixed = variable(.moveFixed).integer != 0 || clients[client].persistent.isMoveFixed
        if isFixed {
            command.serverTime = (command.serverTime &+ moveStep &- 1) / moveStep &* moveStep
            clients[client].persistent.command = command
        }
        if level.intermissionTime != 0 { return thinkInIntermission(client) }
        if clients[client].session.team == Team.spectator.rawValue {
            if clients[client].session.spectatorState == SpectatorState.scoreboard.rawValue { return }
            return try thinkAsSpectator(number, command: command)
        }
        guard try checkInactivity(client) else { return }
        if level.time > clients[client].rewardTime { clients[client].playerState.effects.subtract(Self.awards) }
        try movePlayer(number, command: command, isFixed: isFixed, step: moveStep)
        guard clients[client].playerState[.health] <= 0 else {
            return runTimers(number, milliseconds: milliseconds)
        }
        // A dead player waits for attack or use, or for g_forcerespawn.
        guard level.time > clients[client].respawnTime else { return }
        let forceRespawn = variable(.forceRespawn).integer
        if forceRespawn > 0 && level.time &- clients[client].respawnTime > forceRespawn &* 1000 {
            return try respawn(number)
        }
        if CommandButtons(rawValue: command.buttons).isDisjoint(with: [.attack, .useHoldable]) { return }
        try respawn(number)
    }

    /// Moves a playing client by its command, then handles what the move did (the `Pmove` call in
    /// `ClientThink_real`, `g_active.c`).
    ///
    /// A dead player passes through bodies, and a bot is also stopped by bot clips.
    ///
    /// - Parameters:
    ///   - number: The client's entity.
    ///   - command: The command, with its time already kept in range.
    ///   - isFixed: Whether moves are cut into steps of a fixed length (`pmove_fixed`).
    ///   - step: The length of those steps, in milliseconds (`pmove_msec`).
    /// - Throws: `EngineError` when the server stops the module or a move's events, touches or shots fail.
    private mutating func movePlayer(
        _ number: Int, command: UserCommand, isFixed: Bool, step: Int32
    ) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let gauntletHit = try startMove(number, command: command)
        var move = PlayerMove(player: clients[client].playerState, command: clients[client].persistent.command)
        move.gauntletHit = gauntletHit
        let isBot = entities[number].shared.serverFlags.contains(.bot)
        move.traceMask =
            clients[client].playerState.movementType == MovementType.dead.rawValue
            ? ContentFlags.playerSolid.subtracting(.body)
            : isBot ? ContentFlags.playerSolid.union(.botClip) : .playerSolid
        move.noFootsteps = variable(.deathmatchFlags).integer & Self.noFootstepsFlag > 0
        move.isFixed = isFixed
        move.fixedMilliseconds = step
        let oldEventSequence = clients[client].playerState.eventSequence
        clients[client].oldOrigin = clients[client].playerState.origin
        try self.move(&move)
        clients[client].playerState = move.player
        try finishMove(number, move: move, oldEventSequence: oldEventSequence)
    }

    /// Keeps `pmove_msec` between 8 and 33 (part of `ClientThink_real`, `g_active.c`).
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    private mutating func clampMoveMilliseconds() throws(EngineError) {
        let step = variable(.moveMilliseconds).integer
        if step < 8 {
            try services.setVariable("pmove_msec", to: "8")
        } else if step > 33 {
            try services.setVariable("pmove_msec", to: "33")
        }
    }

    /// Sets a player's movement type, gravity and speed for its move, and checks what its weapon does first
    /// (the set-up of `ClientThink_real`, `g_active.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - command: The command it moves through.
    /// - Returns: Whether the gauntlet struck, which the move needs to count the attack.
    /// - Throws: `EngineError` when the gauntlet's trace or damage fails or the hook can't be freed.
    private mutating func startMove(_ number: Int, command: UserCommand) throws(EngineError) -> Bool {
        guard let client = entities[number].client else { return false }
        let movementType: MovementType =
            clients[client].isNoClipping
            ? .noClip : clients[client].playerState[.health] <= 0 ? .dead : .normal
        clients[client].playerState.movementType = movementType.rawValue
        clients[client].playerState.gravity = Int32(truncating: variable(.gravity).value)
        var speed = Int32(truncating: variable(.speed).value)
        if clients[client].playerState[.haste] != 0 { speed = Int32(truncating: Float(speed) * 1.3) }
        clients[client].playerState.speed = speed
        let buttons = CommandButtons(rawValue: command.buttons)
        let weapon = clients[client].playerState.weapon
        if weapon == Weapon.grapplingHook.rawValue, let hook = clients[client].hook, !buttons.contains(.attack) {
            try freeHook(hook)
        }
        var gauntletHit = false
        if weapon == Weapon.gauntlet.rawValue && !buttons.contains(.talk) && buttons.contains(.attack)
            && clients[client].playerState.weaponTime <= 0
        {
            gauntletHit = try checkGauntletAttack(number)
        }
        if entities[number].flags & Self.forceGestureFlag != 0 {
            entities[number].flags &= ~Self.forceGestureFlag
            clients[client].persistent.command.buttons |= CommandButtons.gesture.rawValue
        }
        return gauntletHit
    }

    /// Writes a moved player into its entity, sends its events, links it and runs what it touched, then latches
    /// its buttons (the end of `ClientThink_real`, `g_active.c`).
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - move: The move just run.
    ///   - oldEventSequence: The player's event sequence before the move.
    /// - Throws: `EngineError` as ``runEvents(of:from:)`` and ``touchTriggers(of:)`` do.
    private mutating func finishMove(_ number: Int, move: PlayerMove, oldEventSequence: Int32) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if clients[client].playerState.eventSequence != oldEventSequence { entities[number].eventTime = level.time }
        try writeEntity(of: number)
        if !clients[client].playerState.effects.contains(.firing) { clients[client].isFireHeld = false }
        entities[number].shared.origin = entities[number].state.position.base
        entities[number].shared.minimums = move.box.minimum
        entities[number].shared.maximums = move.box.maximum
        entities[number].waterLevel = move.waterLevel
        entities[number].waterType = Int32(bitPattern: move.waterType.rawValue)
        try runEvents(of: number, from: oldEventSequence)
        try services.link(handle(of: number), in: &self)
        if !clients[client].isNoClipping { try touchTriggers(of: number) }
        entities[number].shared.origin = clients[client].playerState.origin
        try testBotNavigation(at: entities[number].shared.origin)
        try touchImpacts(of: number, touched: move.touchedEntities)
        if clients[client].playerState.eventSequence != oldEventSequence { entities[number].eventTime = level.time }
        clients[client].oldButtons = clients[client].buttons
        clients[client].buttons = clients[client].persistent.command.buttons
        clients[client].latchedButtons |= clients[client].buttons & ~clients[client].oldButtons
    }

    /// Writes a player into its entity, extrapolated under `g_smoothClients`, and sends its next predictable
    /// event to the other clients.
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when there is no free entity for the event.
    mutating func writeEntity(of number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let time = variable(.smoothClients).integer != 0 ? clients[client].playerState.commandTime : nil
        clients[client].playerState.write(into: &entities[number].state, extrapolatingFrom: time, snapping: true)
        try sendPendingPredictableEvents(of: client)
    }
}
