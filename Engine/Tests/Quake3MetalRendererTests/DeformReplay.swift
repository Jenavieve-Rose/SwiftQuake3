// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's vertex deforms and effect surfaces, run by the steps of `assets-deforms.txt` and written as the rows
/// `Reference/id/assets_deforms.c` writes for id's `RB_DeformTessGeometry` and `RB_SurfaceEntity`.
///
/// Files, materials and vertices are a ``StageReplay``'s. `triangle` and `clearindexes` set the triangles,
/// `deformview`, `deformentity` and `rendertext` the ``DeformScene``, and `deform` runs a material's deforms
/// through ``DeformMaths`` on a copy of the vertices and triangles, writing what they became. `effectview` and
/// `railcvars` set the rest of an ``EffectSurfaces/View``, and `effect` writes an entity's pieces from
/// ``EffectSurfaces``.
///
/// ```swift
/// var replay = try DeformReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct DeformReplay {
    /// The replay that holds the files, the materials and the vertices.
    var stages: StageReplay

    /// The triangles, three indexes each, in the order the steps added them.
    private(set) var indexes: [UInt32] = []

    /// The time, viewer, entity and texts, as the steps last set them; the times are each `deform` step's.
    private(set) var scene = DeformScene(time: 0, viewTime: 0)

    /// The material the last `deform` step found, or `nil` when it found none.
    private(set) var lastMaterial: Material?

    /// The view and rail cvars the effect surfaces read; the axes and mirror are the deform scene's.
    private var effectView = EffectSurfaces.View(origin: .zero, axis: Axis(forward: .zero, left: .zero, up: .zero))

    /// Creates a replay whose files are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws { stages = try StageReplay(trace) }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: `EngineError` from the registry, other than a drop, which becomes an `error` row as in id's.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "triangle": indexes += (0..<3).map { UInt32(step.number($0)) }
        case "clearindexes": indexes = []
        case "deformview":
            let n = (0..<9).map { StageReplay.float(step.field($0)) }
            scene.viewAxis = Self.axis(n)
            scene.isMirror = step.number(9) != 0
        case "deformentity":
            let n = (1..<19).map { StageReplay.float(step.field($0)) }
            scene.isWorld = step.field(0) == "world"
            scene.entityOrigin = Vector3(n[0], n[1], n[2])
            scene.entityAxis = Self.axis(Array(n[3..<12]))
            // The world entity's own fields are id's zeros.
            scene.hasUnnormalisedAxes = !scene.isWorld && step.number(13) != 0
            scene.shadowPlane = scene.isWorld ? 0 : n[13]
            scene.lightDirection = scene.isWorld ? .zero : Vector3(n[14], n[15], n[16])
        case "rendertext":
            let number = step.number(0)
            let text = Array((step.fields.count > 1 ? step.field(1) : "").gameBytes.prefix(31))
            for index in 0..<32 { scene.texts[number * 32 + index] = index < text.count ? text[index] : 0 }
        case "deform": return try deform(step)
        case "effectview":
            effectView.origin = Vector3(
                StageReplay.float(step.field(0)), StageReplay.float(step.field(1)), StageReplay.float(step.field(2)))
        case "railcvars":
            effectView.railWidth = Int32(step.number(0))
            effectView.railCoreWidth = Int32(step.number(1))
            effectView.railSegmentLength = StageReplay.float(step.field(2))
        case "effect": return effect(step)
        default: return try stages.run(step)
        }
        return []
    }

    /// Runs a `deform` step: finds the material and writes its deforms' results.
    ///
    /// - Parameter step: The step: the material's name, the time in seconds and the view's time in milliseconds.
    /// - Returns: A `deformed` row, then a `point` row for each vertex and an `index` row for each triangle, or an
    ///   `error` row.
    /// - Throws: `EngineError` other than a drop.
    private mutating func deform(_ step: ReferenceTrace.Step) throws -> [[String]] {
        guard var registry = stages.materials.registry else { return [] }
        defer { stages.materials.registry = registry }
        scene.time = StageReplay.float(step.field(1))
        scene.viewTime = Int32(step.number(2))
        lastMaterial = nil
        var notices: [ConsoleNotice] = []
        do {
            let handle = try registry.find(step.field(0), lightmap: .none, mipmapsRawImage: true)
            let material = registry[handle]
            notices = registry.takeNotices()
            lastMaterial = material
            var vertices = stages.vertices
            var triangles = indexes
            try DeformMaths.deform(
                &vertices, indexes: &triangles, deforms: material.deforms[...], material: material.name,
                scene: scene, notices: &notices)
            return MaterialReplay.printed(notices) + Self.rows(material.deforms.count, vertices, triangles)
        } catch {
            guard case .drop(let message) = error else { throw error }
            return MaterialReplay.printed(notices + registry.takeNotices()) + [["error", message]]
        }
    }

    /// Runs an `effect` step: makes an entity's surface and writes it.
    ///
    /// - Parameter step: The step: the kind, origin, old origin, radius, rotation and colour.
    /// - Returns: An `effect` row with the counts, then a `point` row for each vertex and an `index` row for each
    ///   triangle.
    private func effect(_ step: ReferenceTrace.Step) -> [[String]] {
        var entity = RenderEntity()
        let n = (1..<9).map { StageReplay.float(step.field($0)) }
        entity.type = Int32(step.number(0))
        entity.origin = Vector3(n[0], n[1], n[2])
        entity.oldOrigin = Vector3(n[3], n[4], n[5])
        entity.radius = n[6]
        entity.rotation = n[7]
        entity.shaderColour = SIMD4((9..<13).map { UInt8(step.number($0)) })
        var view = effectView
        view.axis = scene.viewAxis
        view.isMirror = scene.isMirror
        var vertices: [SurfaceVertex] = []
        var triangles: [UInt32] = []
        for piece in EffectSurfaces.pieces(of: entity, view: view) {
            triangles += piece.indexes.map { UInt32(vertices.count) + $0 }
            vertices += piece.vertices
        }
        return [["effect", "\(vertices.count) \(triangles.count)"]] + Self.rows(vertices, triangles)
    }

    /// Returns the rows id writes after its deforms: the counts, each vertex and each triangle.
    ///
    /// - Parameters:
    ///   - deformCount: The material's deforms.
    ///   - vertices: The vertices they left.
    ///   - triangles: The indexes they left.
    /// - Returns: The rows.
    static func rows(_ deformCount: Int, _ vertices: [SurfaceVertex], _ triangles: [UInt32]) -> [[String]] {
        [["deformed", "\(deformCount) \(vertices.count) \(triangles.count)"]] + rows(vertices, triangles)
    }

    /// Returns a `point` row for each vertex and an `index` row for each triangle, as id writes them.
    ///
    /// - Parameters:
    ///   - vertices: The vertices.
    ///   - triangles: Three indexes for each triangle.
    /// - Returns: The rows.
    static func rows(_ vertices: [SurfaceVertex], _ triangles: [UInt32]) -> [[String]] {
        var rows: [[String]] = []
        for (number, vertex) in vertices.enumerated() {
            let floats = [
                vertex.position.x, vertex.position.y, vertex.position.z, vertex.normal.x, vertex.normal.y,
                vertex.normal.z, vertex.texture.x, vertex.texture.y, vertex.lightmap.x, vertex.lightmap.y,
            ]
            let colour = (0..<4).map { StageReplay.twoDigits(vertex.colour[$0]) }.joined()
            let fields = [String(number)] + floats.map(\.bitPattern.eightHexadecimalDigits) + [colour]
            rows.append(["point", fields.joined(separator: " ")])
        }
        for start in stride(from: 0, to: triangles.count - 2, by: 3) {
            rows.append(["index", "\(triangles[start]) \(triangles[start + 1]) \(triangles[start + 2])"])
        }
        return rows
    }

    /// Returns axes from nine numbers: forward, left and up.
    ///
    /// - Parameter n: The numbers.
    /// - Returns: The axes.
    private static func axis(_ n: [Float]) -> Axis {
        Axis(forward: Vector3(n[0], n[1], n[2]), left: Vector3(n[3], n[4], n[5]), up: Vector3(n[6], n[7], n[8]))
    }
}
