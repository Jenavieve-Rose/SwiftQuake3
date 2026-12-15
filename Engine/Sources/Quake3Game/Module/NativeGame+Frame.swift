// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How long an entity's event lasts, in milliseconds (`EVENT_VALID_MSEC`, `bg_public.h`).
    static let eventDuration: Int32 = 300

    /// How often team locations are updated, in milliseconds (`TEAM_LOCATION_UPDATE_TIME`, `g_team.h`).
    static let teamLocationInterval: Int32 = 1000

    /// Advances the level to a new time (`G_RunFrame`, `g_main.c`).
    ///
    /// - Parameter levelTime: The server's time in milliseconds.
    /// - Throws: `EngineError` when an engine call fails or an entity has nothing to think.
    mutating func advance(to levelTime: Int32) throws(EngineError) {
        guard !level.isRestarted else { return }
        level.frameNumber &+= 1
        level.previousTime = level.time
        level.time = levelTime
        try updateVariables()
        var number = 0
        while number < level.entityCount {
            try runEntity(number)
            number += 1
        }
        for client in 0..<level.maximumClients where entities[client].isInUse { try endClientFrame(client) }
        try checkTournament()
        try checkExitRules()
        try checkTeamStatus()
        try checkVote()
        try checkTeamVote(.red)
        try checkTeamVote(.blue)
        try checkVariables()
        if variable(.listEntity).integer != 0 {
            for index in entities.indices {
                print("%4i: %s\n", .integer(Int32(index)), .string(entities[index].classname))
            }
            try services.setVariable("g_listEntity", to: "0")
        }
    }

    /// Clears an entity's old event and runs it for the frame (the loop of `G_RunFrame`, `g_main.c`).
    ///
    /// - Parameter number: The entity's number.
    /// - Throws: `EngineError` when its run fails.
    private mutating func runEntity(_ number: Int) throws(EngineError) {
        let entity = entities[number]
        guard entity.isInUse else { return }
        if level.time &- entity.eventTime > Self.eventDuration {
            if entity.state.event != 0 {
                entities[number].state.event = 0
                if let client = entity.client { clients[client].playerState.externalEvent = 0 }
            }
            if entity.freeAfterEvent {
                try freeEntity(number)
                return
            } else if entity.unlinkAfterEvent {
                entities[number].unlinkAfterEvent = false
                try services.unlink(handle(of: number), in: &self)
            }
        }
        guard !entity.freeAfterEvent, entities[number].shared.isLinked || !entity.neverFree else { return }
        switch EntityType(rawValue: entity.state.entityType) {
        case .missile?: return try runMissile(number)
        case .item?: return try runItem(number)
        case .mover?: return try runMover(number)
        default: break
        }
        if entity.isPhysicsObject { return try runItem(number) }
        if number < Self.clientLimit { return try runClient(number) }
        try runThink(number)
    }

    /// Runs an entity's think function when its time has come (`G_RunThink`, `g_main.c`).
    ///
    /// id keeps the think time in a `float`, so the comparison with the level's time rounds as the bytecode's does.
    ///
    /// - Parameter number: The entity's number.
    /// - Throws: `EngineError.drop` when the entity has no think function (`NULL ent->think`).
    mutating func runThink(_ number: Int) throws(EngineError) {
        let thinkTime = Float(entities[number].nextThink)
        guard thinkTime > 0, thinkTime <= Float(level.time) else { return }
        entities[number].nextThink = 0
        guard let think = entities[number].think else { throw .drop("NULL ent->think") }
        switch think {
        case .freeEntity: try freeEntity(number)
        case .sinkBody: try sinkBody(number)
        case .explodeMissile: try explodeMissile(number)
        case .freeHook: try freeHook(number)
        case .followHook: followHook(number)
        case .finishSpawningItem: try finishSpawningItem(number)
        case .returnDroppedFlag: try returnDroppedFlag(number)
        case .stopCelebrating: stopCelebrating(number)
        case .startCelebrating: startCelebrating(number)
        case .placePodium: placePodium(number)
        case .respawnItem: try respawnItem(number)
        case .locateCamera: try locateCamera(number)
        case .finishShooter: finishShooter(number)
        case .endWait: entities[number].nextThink = 0
        case .fireAlways:
            try useTargets(of: number, activator: number)
            try freeEntity(number)
        case .aimAtTarget: try aimAtTarget(number)
        case .fireTimer: try fireTimer(number)
        case .fireDelayed: try useTargets(of: number, activator: entities[number].activator)
        case .startLaser: try startLaser(number)
        case .fireLaser: try fireLaser(number)
        case .linkLocations: try linkLocations()
        case .returnToFirstPosition: try returnToFirstPosition(number)
        case .matchTeam: try matchTeam(number, to: entities[number].moverState, at: level.time)
        case .spawnDoorTrigger: try spawnDoorTrigger(number)
        case .beginMoving:
            entities[number].state.position.time = level.time
            entities[number].state.position.kind = TrajectoryKind.linearStop.rawValue
        case .setUpTrainTargets: try setUpTrainTargets(number)
        }
    }

    /// Runs a passed vote's command when its time comes, and ends a vote that passed, failed or timed out
    /// (`CheckVote`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when an engine call fails.
    private mutating func checkVote() throws(EngineError) {
        if level.voteExecuteTime != 0 && level.voteExecuteTime < level.time {
            level.voteExecuteTime = 0
            services.executeConsoleText(QVMFormat.format("%s\n", .string(level.voteText)), timing: .append)
        }
        guard level.voteTime != 0 else { return }
        if level.time &- level.voteTime >= Self.voteDuration {
            try services.sendServerCommand("print \"Vote failed.\n\"", to: nil, in: &self)
        } else if level.voteYes > level.votingClientCount / 2 {
            try services.sendServerCommand("print \"Vote passed.\n\"", to: nil, in: &self)
            level.voteExecuteTime = level.time &+ 3000
        } else if level.voteNo >= level.votingClientCount / 2 {
            try services.sendServerCommand("print \"Vote failed.\n\"", to: nil, in: &self)
        } else {
            return
        }
        level.voteTime = 0
        try services.setConfigurationString("", at: GameConfigurationStrings.voteTime, in: &self)
    }

    /// How long a vote lasts, in milliseconds (`VOTE_TIME`, `bg_public.h`).
    static let voteDuration: Int32 = 30000

    /// Ends a team's vote that passed, failed or timed out (`CheckTeamVote`, `g_main.c`).
    ///
    /// - Parameter team: The red or the blue team.
    /// - Throws: `EngineError` when an engine call fails.
    private mutating func checkTeamVote(_ team: Team) throws(EngineError) {
        let side = team == .red ? 0 : 1
        guard level.teamVoteTime[side] != 0 else { return }
        if level.time &- level.teamVoteTime[side] >= Self.voteDuration {
            try services.sendServerCommand("print \"Team vote failed.\n\"", to: nil, in: &self)
        } else if level.teamVoteYes[side] > level.teamVotingClientCount[side] / 2 {
            try services.sendServerCommand("print \"Team vote passed.\n\"", to: nil, in: &self)
            if level.teamVoteText[side].gameBytes.starts(with: "leader".utf8) {
                let named = String(gameBytes: Array(level.teamVoteText[side].gameBytes.dropFirst(7)))
                try setLeader(of: team.rawValue, to: Int(QVMLibrary.integer(from: named)))
            } else {
                services.executeConsoleText(
                    QVMFormat.format("%s\n", .string(level.teamVoteText[side])), timing: .append)
            }
        } else if level.teamVoteNo[side] >= level.teamVotingClientCount[side] / 2 {
            try services.sendServerCommand("print \"Team vote failed.\n\"", to: nil, in: &self)
        } else {
            return
        }
        level.teamVoteTime[side] = 0
        try services.setConfigurationString(
            "", at: GameConfigurationStrings.teamVoteTime + side, in: &self)
    }
}
