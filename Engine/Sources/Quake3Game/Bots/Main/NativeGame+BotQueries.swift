// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotAI_Trace`, `BotAI_GetClientState`, `BotAI_GetEntityState`,
// `BotAI_GetSnapshotEntity`, `BotAI_BotInitialChat`, `BotEntityInfo`, `NumBots`, `BotTeamLeader`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns what a box moving through the world hits, as the bot AI reads it (`BotAI_Trace`).
    ///
    /// id copies the game's trace into the library's form and zeroes the fields the game has no value for.
    ///
    /// ```swift
    /// let trace = try botTrace(from: eye, minimums: .zero, maximums: .zero, to: target, passing: client, mask: mask)
    /// ```
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - minimums: The box's lowest corner, from its origin.
    ///   - maximums: The box's highest corner, from its origin.
    ///   - end: Where the box would end.
    ///   - passing: The entity the trace ignores.
    ///   - mask: The contents that stop the box, `CONTENTS_*` bits.
    /// - Returns: The trace.
    /// - Throws: `EngineError` when the engine's trace fails.
    mutating func botTrace(
        from start: Vector3, minimums: Vector3, maximums: Vector3, to end: Vector3, passing: Int, mask: Int32
    ) throws(EngineError) -> BotTrace {
        let query = TraceQuery(
            start: start, end: end, box: Bounds(minimum: minimums, maximum: maximums),
            mask: ContentFlags(rawValue: UInt32(bitPattern: mask)))
        let trace = try services.trace(query, passing: Int32(passing), in: &self)
        let result = trace.result
        return BotTrace(
            allSolid: result.isAllSolid, startSolid: result.startsInSolid, fraction: result.fraction,
            endPosition: result.endPosition, plane: result.plane ?? Plane(slantedNormal: Vector3(), distance: 0),
            surfaceFlags: Int32(bitPattern: result.surfaceFlags.rawValue), entity: trace.entityNumber)
    }

    /// Returns a client's player state, or `nil` for a free entity or one without a client
    /// (`BotAI_GetClientState`).
    ///
    /// - Parameter client: The client number.
    /// - Returns: The player state.
    func botClientState(_ client: Int) -> PlayerState? {
        guard entities[client].isInUse, let number = entities[client].client else { return nil }
        return clients[number].playerState
    }

    /// Returns an entity's state if a client could see it, or a cleared state with `nil` (`BotAI_GetEntityState`).
    ///
    /// - Parameter number: The entity's number.
    /// - Returns: The state, or `nil` for a free, unlinked or hidden entity.
    func botVisibleEntityState(_ number: Int) -> EntityState? {
        let entity = entities[number]
        guard entity.isInUse, entity.shared.isLinked, !entity.shared.serverFlags.contains(.noClient) else {
            return nil
        }
        return entity.state
    }

    /// Returns the next entity of a bot's last snapshot and its state (`BotAI_GetSnapshotEntity`).
    ///
    /// ```swift
    /// var sequence = 0
    /// while let (next, state) = botSnapshotEntityState(of: client, at: sequence) { sequence = next }
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - sequence: The entity's position in the snapshot.
    /// - Returns: The position after it and the entity's state (`nil` for one a client can't see), or `nil` past
    ///   the snapshot's last entity.
    func botSnapshotEntityState(of client: Int, at sequence: Int) -> (next: Int, state: EntityState?)? {
        let number = botSnapshotEntity(of: client, at: sequence)
        guard number != -1 else { return nil }
        return (sequence + 1, botVisibleEntityState(Int(number)))
    }

    /// Chooses an initial chat of a type with the bot's synonym contexts and up to eight variables
    /// (`BotAI_BotInitialChat`).
    ///
    /// id's variadic list stops at its first null pointer; here the list is the array.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - type: The chat's type, such as `game_enter`.
    ///   - variables: The texts for the chat's variables, at most eight.
    /// - Throws: `EngineError` when the library or a later chunk's call fails.
    mutating func botInitialChat(_ client: Int, type: String, variables: [String]) throws(EngineError) {
        let contexts = try synonymContext(client)
        try botInitialChat(
            bots.states[client].chatState, type: type, contexts: Int32(bitPattern: contexts),
            variables: Array(variables.prefix(BotMessageMatch.variableCapacity)))
    }

    /// Returns what the area awareness system knows of an entity (`BotEntityInfo`).
    ///
    /// - Parameter entity: The entity's number.
    /// - Returns: The entity's information.
    /// - Throws: `EngineError` when the library fails.
    mutating func botEntityInformation(_ entity: Int) throws(EngineError) -> AASEntityInfo {
        try entityInformation(entity)
    }

    /// The number of bots set up (`NumBots`).
    var botCount: Int32 { bots.botCount }

    /// Returns `true` if a bot's team leader is a bot that is set up; otherwise, `false` (`BotTeamLeader`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the leader the bot follows is a bot; otherwise, `false`.
    /// - Throws: `EngineError` when a later chunk's call fails.
    func isBotTeamLeader(_ client: Int) throws(EngineError) -> Bool {
        let leader = try clientNumber(named: bots.states[client].team.leader)
        guard bots.states.indices.contains(leader) else { return false }
        return bots.states[leader].isAllocated && bots.states[leader].isInUse
    }
}
