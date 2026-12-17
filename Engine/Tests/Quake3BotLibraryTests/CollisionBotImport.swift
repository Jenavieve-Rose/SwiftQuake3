import Quake3Assets
// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Collision
import Quake3Foundation

/// The engine as the comparison harness's bot captures give it to id's library, over the port's collision code
/// (`Reference/id/bots.c`).
///
/// The harness has no server, so nothing but the world is linked: traces meet only the world, a trace against an
/// entity meets nothing, and a model's box is the inline model's. Printed text is kept, with the server's prefix
/// for its kind, until a replay takes it as a `print` row (``takePrinted()``).
///
/// ```swift
/// let engine = CollisionBotImport()
/// engine.map = try CollisionMap(file)
/// engine.entityText = String(gameBytes: file.entityText)
/// var world = AASWorld()
/// world.setUp(maximumClients: 128, maximumEntities: 1024)
/// ```
final class CollisionBotImport: BotLibraryImport {
    /// The world entity's number, which a trace that hits the world gives (`ENTITYNUM_WORLD`).
    static let worldEntity: Int32 = 1022

    /// The number a trace that hits nothing gives (`ENTITYNUM_NONE`).
    static let noEntity: Int32 = 1023

    /// The loaded map, or `nil` before the first.
    var map: CollisionMap?

    /// The loaded map's entity text (`CM_EntityString`).
    var entityText = ""

    /// The text printed since it was last taken.
    private var printed = ""

    /// Creates an engine with no map.
    init() {}

    /// Returns and clears the text printed since the last call.
    ///
    /// - Returns: The text, empty when nothing was printed.
    func takePrinted() -> String {
        defer { printed = "" }
        return printed
    }

    /// Keeps printed text with the prefix the server gives its kind (`BotImport_Print`, `sv_bot.c`).
    ///
    /// - Parameters:
    ///   - kind: The kind of text.
    ///   - text: The text.
    func print(_ kind: BotPrintKind, _ text: String) { printed += kind.consolePrefix + text }

    /// Returns a box's trace through the world alone, which names the world entity when it hits (`Trace`,
    /// `Reference/id/bots.c`).
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - end: Where the box would end.
    ///   - passEntity: The entity to ignore; nothing but the world is linked, so it changes nothing.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: The trace; a miss before any map is loaded.
    func trace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, passEntity: Int32, contentMask: Int32
    ) -> BotTrace {
        guard let map else { return Self.missed(end) }
        var workspace = TraceWorkspace()
        let result = map.trace(
            TraceQuery(
                start: start, end: end, box: Bounds(minimum: mins, maximum: maxs),
                mask: ContentFlags(rawValue: UInt32(bitPattern: contentMask))),
            using: &workspace)
        return BotTrace(
            allSolid: result.isAllSolid, startSolid: result.startsInSolid, fraction: result.fraction,
            endPosition: result.endPosition, plane: result.plane ?? Plane(normal: .zero, distance: 0),
            surfaceFlags: Int32(bitPattern: result.surfaceFlags.rawValue),
            entity: result.fraction != 1 ? Self.worldEntity : Self.noEntity)
    }

    /// Returns a trace that meets nothing, as against an entity that isn't linked (`EntityTrace`,
    /// `Reference/id/bots.c`).
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - end: Where the box would end.
    ///   - entity: The entity's number.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: A trace that reaches `end`.
    func entityTrace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, entity: Int32, contentMask: Int32
    ) -> BotTrace {
        Self.missed(end)
    }

    /// Returns a trace that met nothing on its way to `end`.
    ///
    /// - Parameter end: Where the trace ends.
    /// - Returns: The trace.
    private static func missed(_ end: Vector3) -> BotTrace {
        BotTrace(
            allSolid: false, startSolid: false, fraction: 1, endPosition: end,
            plane: Plane(normal: .zero, distance: 0), surfaceFlags: 0, entity: noEntity)
    }

    /// Returns the world's contents at a point (`PointContents`, `Reference/id/bots.c`).
    ///
    /// - Parameter point: The point.
    /// - Returns: id's content bits; 0 before any map is loaded.
    func pointContents(at point: Vector3) -> Int32 {
        map.map { Int32(bitPattern: $0.contents(at: point).rawValue) } ?? 0
    }

    /// Returns `true` if one point's cluster may see the other's and their areas are connected; otherwise,
    /// `false` (`InPVS`, `Reference/id/bots.c`).
    ///
    /// - Parameters:
    ///   - first: The point that sees.
    ///   - second: The point seen.
    /// - Returns: Whether the second point may be visible.
    func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool {
        guard let map else { return false }
        let viewer = map.leafs[map.leafIndex(at: first)]
        let target = map.leafs[map.leafIndex(at: second)]
        guard map.canSee(target.cluster, from: viewer.cluster) else { return false }
        return AreaConnections(areaCount: map.areaCount).areConnected(viewer.area, target.area)
    }

    /// Returns an inline model's box, made a cube of its radius when it is turned (`ModelBounds`,
    /// `Reference/id/bots.c`).
    ///
    /// - Parameters:
    ///   - model: The inline model's number.
    ///   - angles: The model's angles, in degrees.
    /// - Returns: The box's corners and a zero origin; all zero for a model the map hasn't.
    func modelBounds(model: Int32, angles: Vector3) -> (mins: Vector3, maxs: Vector3, origin: Vector3) {
        guard let map, let clip = try? map.model(at: Int(model)) else { return (.zero, .zero, .zero) }
        var bounds = map.bounds(of: clip)
        if angles != .zero {
            let radius = bounds.radius
            bounds = Bounds(minimum: Vector3(repeating: -radius), maximum: Vector3(repeating: radius))
        }
        return (bounds.minimum, bounds.maximum, .zero)
    }

    /// Ignores a bot's command: the captures have no server to run it.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command.
    func clientCommand(client: Int32, _ command: String) {}
}
