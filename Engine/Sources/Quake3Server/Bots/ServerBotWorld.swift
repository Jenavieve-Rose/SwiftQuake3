// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_bot.c (`BotImport_*`, `BotClientCommand`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3Foundation

/// The server's world as the bot library sees it during one of its calls (`botlib_import_t`, filled by
/// `SV_BotInitBotLib` in `sv_bot.c`).
///
/// The bridge makes one for each call that reaches the library, around the game module the call came with. What
/// needs only the server it answers itself: printing, what can see what, the map's entity text and its models'
/// boxes. What needs the module's entities, traces, contents and a bot's commands, it asks the bridge as a
/// ``BotWorldRequest``, through a closure that holds the module for that call alone.
///
/// The library's import doesn't throw. An error on the way, the module failing or the library printing
/// `PRT_EXIT`, is kept in ``error``; later questions get empty answers, and the bridge throws the error when the
/// library's call returns.
///
/// ```swift
/// let world = ServerBotWorld(bridge: bridge) { request throws(EngineError) in
///     try bridge.answer(request, in: &game)
/// }
/// world.clientCommand(client: 2, "say hello")
/// if let error = world.error { throw error }
/// ```
final class ServerBotWorld: BotLibraryImport {
    /// The bridge, for printing and the map.
    private let bridge: GameBridge

    /// Answers a question that needs the game module.
    private let answer: (BotWorldRequest) throws(EngineError) -> BotWorldAnswer

    /// The first error during the library's call, which the bridge throws when the call returns.
    private(set) var error: EngineError?

    /// Creates the world of one library call.
    ///
    /// - Parameters:
    ///   - bridge: The bridge, for printing and the map.
    ///   - answer: Answers a question that needs the game module; it is called only during the library's call.
    init(bridge: GameBridge, answer: @escaping (BotWorldRequest) throws(EngineError) -> BotWorldAnswer) {
        self.bridge = bridge
        self.answer = answer
    }

    /// Asks the bridge a question, unless an error came before; keeps the error the question raises.
    ///
    /// - Parameter request: The question.
    /// - Returns: The answer, or `nil` when there was an error.
    private func ask(_ request: BotWorldRequest) -> BotWorldAnswer? {
        guard error == nil else { return nil }
        do {
            return try answer(request)
        } catch {
            self.error = error
            return nil
        }
    }

    /// Keeps the first error.
    ///
    /// - Parameter error: The error.
    private func record(_ error: EngineError) {
        if self.error == nil { self.error = error }
    }

    /// Prints the library's text on the server's console, coloured and labelled by kind (`BotImport_Print`).
    ///
    /// `PRT_EXIT` ends the level instead, as id's `Com_Error(ERR_DROP)` does, once the library's call returns.
    ///
    /// - Parameters:
    ///   - kind: The kind of message.
    ///   - text: The text.
    func print(_ kind: BotPrintKind, _ text: String) {
        switch kind {
        case .message: bridge.print(text)
        case .warning: bridge.print("^3Warning: \(text)")
        case .error: bridge.print("^1Error: \(text)")
        case .fatal: bridge.print("^1Fatal: \(text)")
        case .exit: record(.drop("^1Exit: \(text)"))
        }
    }

    /// Moves a box through the map and its entities (`BotImport_Trace`, `SV_Trace` without a capsule).
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lowest corner about its origin.
    ///   - maxs: The box's highest corner about its origin.
    ///   - end: Where the box would end.
    ///   - passEntity: The entity that moves, which isn't in its own way.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: What stopped the box, or an empty trace after an error.
    func trace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, passEntity: Int32, contentMask: Int32
    ) -> BotTrace {
        let query = Self.query(from: start, mins: mins, maxs: maxs, to: end, contentMask: contentMask)
        guard case .trace(let trace) = ask(.trace(query, passing: passEntity)) else { return Self.emptyTrace }
        return trace
    }

    /// Moves a box against one entity and nothing else (`BotImport_EntityTrace`, `SV_ClipToEntity`).
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lowest corner about its origin.
    ///   - maxs: The box's highest corner about its origin.
    ///   - end: Where the box would end.
    ///   - entity: The entity's number.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: What the entity did to the box, or an empty trace after an error.
    func entityTrace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, entity: Int32, contentMask: Int32
    ) -> BotTrace {
        let query = Self.query(from: start, mins: mins, maxs: maxs, to: end, contentMask: contentMask)
        guard case .trace(let trace) = ask(.entityTrace(query, entity: entity)) else { return Self.emptyTrace }
        return trace
    }

    /// Returns what fills a point, the map's contents and every entity's (`BotImport_PointContents`,
    /// `SV_PointContents` passing no entity).
    ///
    /// - Parameter point: The point.
    /// - Returns: The `CONTENTS_*` bits, or 0 after an error.
    func pointContents(at point: Vector3) -> Int32 {
        guard case .contents(let contents) = ask(.contents(point)) else { return 0 }
        return contents
    }

    /// Returns `true` if one point's cluster can see the other's and their areas are connected; otherwise,
    /// `false` (`BotImport_inPVS`, `SV_inPVS`).
    ///
    /// - Parameters:
    ///   - first: One point.
    ///   - second: The other.
    /// - Returns: Whether the second can be seen from the first, or `false` without a map.
    func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool {
        do {
            return try bridge.canSee(second, from: first, ignoringPortals: false)
        } catch {
            record(error)
            return false
        }
    }

    /// The map's entity text (`BotImport_BSPEntityData`, `CM_EntityString`).
    var entityText: String { String(gameBytes: bridge.bots.entityText) }

    /// Returns the box of one of the map's models, widened to a cube about the origin when the model is turned
    /// (`BotImport_BSPModelMinsMaxsOrigin`).
    ///
    /// - Parameters:
    ///   - model: The model's number in the map, 0 for the world.
    ///   - angles: The model's angles; any that isn't zero makes the box the sphere's cube.
    /// - Returns: The box's corners and its origin, which is always zero; zeros after an error.
    func modelBounds(model: Int32, angles: Vector3) -> (mins: Vector3, maxs: Vector3, origin: Vector3) {
        do {
            var bounds = try bridge.modelBounds(Int(model))
            if angles.x != 0 || angles.y != 0 || angles.z != 0 {
                let radius = bounds.radius
                bounds = Bounds(
                    minimum: Vector3(-radius, -radius, -radius), maximum: Vector3(radius, radius, radius))
            }
            return (bounds.minimum, bounds.maximum, Vector3())
        } catch {
            record(error)
            return (Vector3(), Vector3(), Vector3())
        }
    }

    /// Runs a command for a bot as if its client had sent it, the game allowed to see it (`BotClientCommand`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command.
    func clientCommand(client: Int32, _ command: String) {
        _ = ask(.clientCommand(client: client, command: command))
    }

    /// Returns the query of a box trace with the library's arguments.
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lowest corner about its origin.
    ///   - maxs: The box's highest corner about its origin.
    ///   - end: Where the box would end.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: The query.
    private static func query(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, contentMask: Int32
    ) -> TraceQuery {
        TraceQuery(
            start: start, end: end, box: Bounds(minimum: mins, maximum: maxs), shape: .box,
            mask: ContentFlags(rawValue: UInt32(bitPattern: contentMask)))
    }

    /// The trace an import gives after an error: nothing hit, at the origin.
    private static let emptyTrace = BotTrace(
        allSolid: false, startSolid: false, fraction: 1, endPosition: Vector3(),
        plane: Plane(slantedNormal: Vector3(), distance: 0), surfaceFlags: 0, entity: 0)
}

/// A question the bot library asks during one of its calls that needs the game module's entities.
enum BotWorldRequest {
    /// A box through the map and its entities, passing one entity (`SV_Trace`).
    case trace(TraceQuery, passing: Int32)

    /// A box against one entity (`SV_ClipToEntity`).
    case entityTrace(TraceQuery, entity: Int32)

    /// What fills a point, entities included (`SV_PointContents`).
    case contents(Vector3)

    /// A command for a bot's client (`SV_ExecuteClientCommand`).
    case clientCommand(client: Int32, command: String)
}

/// The bridge's answer to a ``BotWorldRequest``.
enum BotWorldAnswer {
    /// The trace's result.
    case trace(BotTrace)

    /// The point's `CONTENTS_*` bits.
    case contents(Int32)

    /// The request needed no answer.
    case done
}
