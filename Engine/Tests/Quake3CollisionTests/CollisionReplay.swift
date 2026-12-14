// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3TestSupport
import Testing

/// The port's collision code, run by the steps of a trace and written as the rows id's code gives.
///
/// ```swift
/// var replay = CollisionReplay { path in try assets.map(at: path) }
/// for step in trace.steps { #expect(try replay.run(step) == step.rows) }
/// ```
struct CollisionReplay: ~Copyable {
    /// Returns a map by its path.
    private let loadMap: (String) throws -> BSPFile

    /// The map of the last step `loadmap`.
    private var loaded: CollisionMap?

    /// Which of the map's areas are connected.
    private var areas = AreaConnections(areaCount: 0)

    /// The scratch memory of every trace.
    private var workspace = TraceWorkspace()

    /// Which curves the traces stop at.
    private var curves: TraceQuery.CurveOptions = .all

    /// Creates a replay.
    ///
    /// - Parameter loadMap: Returns a map by its path.
    init(loadMap: @escaping (String) throws -> BSPFile) { self.loadMap = loadMap }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a trace.
    /// - Returns: The rows id's code gives when the port agrees with it.
    /// - Throws: The decoder's error when a map is damaged, or an expectation's when no map is loaded.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "loadmap": return [try load(step.field(0))]
        case "force":
            set(step.field(0), to: step.number(1))
            return []
        case "portal": return adjustPortal(step)
        case "areas": return areaRows()
        default: break
        }
        let map = try #require(loaded)
        switch step.verb {
        case "models": return try modelRows(map)
        case "patches": return map.patches.flatMap(Self.rows)
        case "visibility": return visibilityRows(map)
        case "points": return try pointRows(step, map)
        case "leafs": return leafRows(step, map)
        case "traces": return try traceRows(step, map)
        default: return []
        }
    }

    /// Loads a map.
    ///
    /// - Parameter path: The map's path.
    /// - Returns: The map's checksum and the sizes of its parts.
    /// - Throws: The decoder's error.
    private mutating func load(_ path: String) throws -> [String] {
        let map = try CollisionMap(try loadMap(path))
        loaded = map
        areas = AreaConnections(areaCount: map.areaCount)
        let sizes = [map.modelCount, map.clusterCount, map.areaCount, map.leafs.count, map.patches.count]
        return ["map", map.checksum.eightHexadecimalDigits] + sizes.map(String.init)
    }

    /// Changes one of the variables that collision depends on.
    ///
    /// - Parameters:
    ///   - variable: The variable's name.
    ///   - value: Its value.
    private mutating func set(_ variable: String, to value: Int) {
        switch variable {
        case "cm_noCurves": if value != 0 { curves.remove(.solid) } else { curves.insert(.solid) }
        case "cm_playerCurveClip": if value != 0 { curves.insert(.points) } else { curves.remove(.points) }
        case "cm_noAreas": areas.ignoresPortals = value != 0
        default: break
        }
    }

    /// Opens or closes a portal.
    ///
    /// - Parameter step: The two areas and a Boolean value.
    /// - Returns: What id prints when it refuses.
    private mutating func adjustPortal(_ step: ReferenceTrace.Step) -> [[String]] {
        do {
            try areas.adjustPortal(between: step.number(0), and: step.number(1), isOpen: step.number(2) != 0)
            return []
        } catch {
            let line = String(repeating: "*", count: 20)
            return [["print", "\(line)\nERROR: \(error.message)\n\(line)\n"]]
        }
    }

    /// Returns what each area is connected to, from no area first.
    ///
    /// - Returns: A row for each area.
    private func areaRows() -> [[String]] {
        (-1..<areas.areaCount).map { area in
            var bits = [UInt8](repeating: 0, count: areas.byteCount)
            areas.insertBits(ofAreasConnectedTo: area, into: &bits)
            let hexadecimal = bits.map { UInt32($0).eightHexadecimalDigits.suffix(2) }.joined()
            let isConnected = (-1..<areas.areaCount).map { areas.areConnected(area, $0) ? "1" : "0" }.joined()
            return ["area", String(area), hexadecimal, isConnected]
        }
    }

    /// Returns the box round each model.
    ///
    /// - Parameter map: The map.
    /// - Returns: A row for each model, the world first.
    /// - Throws: `EngineError.drop(_:)` when the map lacks a model it counts.
    private func modelRows(_ map: CollisionMap) throws -> [[String]] {
        try (0..<map.modelCount).map { index in
            let bounds = map.bounds(of: try map.model(at: index))
            return ["bounds", bounds.minimum.bits + bounds.maximum.bits]
        }
    }

    /// Returns a curve's planes and facets.
    ///
    /// - Parameter patch: The curve.
    /// - Returns: A row for the curve, one for each plane and one for each facet.
    private static func rows(_ patch: CollisionPatch) -> [[String]] {
        let collider = patch.collider
        var rows = [["patch", String(patch.surfaceIndex), patch.contents.digits, patch.surfaceFlags.digits]]
        rows += collider.planes.map { ["plane", $0.normal.bits + $0.distance.bits, String($0.signBits)] }
        rows += collider.facets.map { facet in
            ["facet", String(facet.surfacePlane)]
                + collider.borders[facet.borders].map { "\($0.planeIndex)\($0.isInward ? "i" : "o")" }
        }
        return rows
    }

    /// Returns what each cluster sees, from outside every cluster first.
    ///
    /// - Parameter map: The map.
    /// - Returns: A row for each viewer.
    private func visibilityRows(_ map: CollisionMap) -> [[String]] {
        (-1..<map.clusterCount).map { viewer in
            ["sees", (0..<map.clusterCount).map { map.canSee($0, from: viewer) ? "1" : "0" }.joined()]
        }
    }

    /// Returns what is at random points (`WritePoint`, `collision.c`).
    ///
    /// - Parameters:
    ///   - step: The seed and the count.
    ///   - map: The map.
    /// - Returns: A row for each point.
    /// - Throws: `EngineError.drop(_:)` when the map lacks a model it counts.
    private func pointRows(_ step: ReferenceTrace.Step, _ map: CollisionMap) throws -> [[String]] {
        var queries = CollisionQueries(map: map, seed: step.number(0))
        var rows: [[String]] = []
        for _ in 0..<step.number(1) {
            let point = queries.point(in: map.bounds(of: .world))
            let index = map.leafIndex(at: point)
            let leaf = map.leafs[index]
            var row = ["point", String(index), String(leaf.cluster), String(leaf.area), map.contents(at: point).digits]
            if map.modelCount > 1 {
                let model = try queries.submodel()
                let inside = queries.point(in: map.bounds(of: model))
                let placement = queries.placement()
                row.append(map.contents(at: inside, in: model).digits)
                row.append(map.contents(at: inside + placement.origin, in: model, placement: placement).digits)
            }
            let box = queries.box()
            row.append(map.contents(at: queries.point(in: box, margin: 1), in: .box(box)).digits)
            rows.append(row)
        }
        return rows
    }

    /// Returns the leafs that random boxes touch (`WriteLeafs`, `collision.c`).
    ///
    /// - Parameters:
    ///   - step: The seed, the count and the longest list.
    ///   - map: The map.
    /// - Returns: A row for each box.
    private func leafRows(_ step: ReferenceTrace.Step, _ map: CollisionMap) -> [[String]] {
        var queries = CollisionQueries(map: map, seed: step.number(0))
        var list = LeafList(limit: step.number(2))
        var rows: [[String]] = []
        for _ in 0..<step.number(1) {
            let point = queries.point(in: map.bounds(of: .world))
            let box = queries.box()
            map.findLeafs(touching: Bounds(minimum: box.minimum + point, maximum: box.maximum + point), into: &list)
            rows.append(["leafs", String(list.last)] + list.leafs.map(String.init))
        }
        return rows
    }

    /// Returns the results of random traces.
    ///
    /// - Parameters:
    ///   - step: The seed, the count, what moves and what it moves through.
    ///   - map: The map.
    /// - Returns: A row for each trace.
    /// - Throws: `EngineError.drop(_:)` when the map has no parts that move, or an expectation's error when the
    ///   step names an unknown target.
    private mutating func traceRows(_ step: ReferenceTrace.Step, _ map: CollisionMap) throws -> [[String]] {
        var queries = CollisionQueries(map: map, seed: step.number(0))
        let shape: TraceQuery.Shape = step.field(2) == "capsule" ? .capsule : .box
        let target = try #require(CollisionQueries.Target(rawValue: step.field(3)))
        var rows: [[String]] = []
        for _ in 0..<step.number(1) {
            let traces =
                target == .world
                ? [queries.worldTrace(shape: shape)] : try queries.modelTraces(against: target, shape: shape)
            for var query in traces {
                query.curves = curves
                rows.append(Self.row(map.trace(query, using: &workspace)))
            }
        }
        return rows
    }

    /// Returns a trace's result as id's code writes it.
    ///
    /// - Parameter result: The result.
    /// - Returns: The row.
    private static func row(_ result: TraceResult) -> [String] {
        let plane = (result.plane?.normal ?? .zero).bits + (result.plane?.distance ?? 0).bits
        return [
            "trace", (result.startsInSolid ? "1" : "0") + (result.isAllSolid ? "1" : "0"), result.fraction.bits,
            result.endPosition.bits, plane, result.surfaceFlags.digits, result.contents.digits,
        ]
    }
}

extension Float {
    /// The number's bits as eight hexadecimal digits.
    fileprivate var bits: String { bitPattern.eightHexadecimalDigits }
}

extension Vector3 {
    /// The bits of the three components, one after the other.
    fileprivate var bits: String { x.bits + y.bits + z.bits }
}

extension ContentFlags {
    /// The flags as a hexadecimal number.
    fileprivate var digits: String { String(rawValue, radix: 16) }
}

extension SurfaceFlags {
    /// The flags as a hexadecimal number.
    fileprivate var digits: String { String(rawValue, radix: 16) }
}
