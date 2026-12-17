// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_bot.c (`BotImport_Trace`, `BotImport_EntityTrace`, `BotImport_PointContents`,
// `BotImport_BSPModelMinsMaxsOrigin`, `BotClientCommand`), server/sv_world.c (`SV_ClipToEntity`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3Foundation
import Quake3Game

/// The answers to the bot library's questions that need the game module (``BotWorldRequest``).
extension GameBridge {
    /// Answers one of the bot library's questions with the module of the call that asked it.
    ///
    /// - Parameters:
    ///   - request: The question.
    ///   - game: The module.
    /// - Returns: The answer.
    /// - Throws: `EngineError` when there is no map, an entity can't be read, or a bot's command fails.
    func answer<Game: GameModule & ~Copyable>(
        _ request: BotWorldRequest, in game: inout Game
    ) throws(EngineError) -> BotWorldAnswer {
        switch request {
        case .trace(let query, let passed):
            let hit = try trace(query, passing: passed, in: &game)
            return .trace(Self.botTrace(hit.result, entity: hit.entityNumber))
        case .entityTrace(let query, let entity):
            return .trace(try clipToEntity(query, entity: entity, in: &game))
        case .contents(let point):
            return .contents(Int32(bitPattern: try contents(at: point, passing: -1, in: &game).rawValue))
        case .clientCommand(let client, let command):
            // id runs it on `svs.clients[client]` unchecked; a number that names no slot is ignored here.
            guard isClient(Int(client)) else { return .done }
            if bots.commandLog != nil {
                bots.commandLog?.append(BotCommandRecord(printedBefore: takeOutput(), client: client, command: command))
            }
            try executeClientCommand(command, of: Int(client), isPassedToGame: true, in: &game)
            return .done
        }
    }

    /// Moves a box against one entity and nothing else (`SV_ClipToEntity`).
    ///
    /// An entity with none of the mask's contents is missed without a trace, and the result is then all zeros but
    /// the fraction, as id clears it. The entity's number is the result's only when the box hit it.
    ///
    /// - Parameters:
    ///   - query: The box and its way.
    ///   - entity: The entity's number.
    ///   - game: The module.
    /// - Returns: The trace as the library takes it.
    /// - Throws: `EngineError` when there is no map, or the entity can't be read or has a model the map doesn't.
    private func clipToEntity<Game: GameState & ~Copyable>(
        _ query: TraceQuery, entity: Int32, in game: inout Game
    ) throws(EngineError) -> BotTrace {
        let layout = layout
        return try withWorld { world throws in
            let handle = try game.entityHandle(Int(entity), in: layout)
            guard !game.contents(of: handle).isDisjoint(with: query.mask) else {
                return Self.botTrace(TraceResult(reaching: Vector3()), entity: 0)
            }
            let result = try world.clip(query, to: handle, in: game)
            return Self.botTrace(result, entity: result.fraction < 1 ? game.number(.number, at: handle) : 0)
        }
    }

    /// Returns the box of one of the map's models (`CM_InlineModel` and `CM_ModelBounds`).
    ///
    /// - Parameter index: The model's number, 0 for the world.
    /// - Returns: The box.
    /// - Throws: `EngineError.drop` when there is no map or no such model.
    func modelBounds(_ index: Int) throws(EngineError) -> Bounds {
        try withWorld { world throws in world.map.bounds(of: try world.map.model(at: index)) }
    }

    /// Returns a trace as the bot library takes it (`bsp_trace_t`), as `BotImport_Trace` copies it.
    ///
    /// - Parameters:
    ///   - result: The trace.
    ///   - entity: The entity it hit.
    /// - Returns: The library's trace; without a plane, the plane is all zeros.
    static func botTrace(_ result: TraceResult, entity: Int32) -> BotTrace {
        BotTrace(
            allSolid: result.isAllSolid, startSolid: result.startsInSolid, fraction: result.fraction,
            endPosition: result.endPosition, plane: result.plane ?? Plane(slantedNormal: Vector3(), distance: 0),
            surfaceFlags: Int32(bitPattern: result.surfaceFlags.rawValue), entity: entity)
    }
}
