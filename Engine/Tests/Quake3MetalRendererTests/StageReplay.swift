// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's stage maths, run by the steps of `assets-stages.txt` and written as the rows
/// `Reference/id/assets_stages.c` writes for id's `ComputeColors` and `ComputeTexCoords`.
///
/// The files, cvars and materials are a ``MaterialReplay``'s. `stagelight`, `vertex`, `clearvertices`, `entity`
/// and `view` set up a ``StageScene`` and its vertices; `stage` finds a material and writes a `vertex` row for
/// each vertex of one of its stages.
///
/// ```swift
/// var replay = try StageReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct StageReplay {
    /// The replay that holds the files and the material registry.
    private var materials: MaterialReplay

    /// The surface's vertices, in the order the steps added them.
    private(set) var vertices: [SurfaceVertex] = []

    /// The time, light, viewer and entity, as the steps last set them; the time is each `stage` step's.
    private(set) var scene = StageScene(time: 0, identityLight: 1, viewOrigin: .zero)

    /// The stage and material the last `stage` step worked out, or `nil` when it found none.
    private(set) var lastStage: (stage: CompiledStage, material: Material)?

    /// Creates a replay whose files are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws { materials = try MaterialReplay(trace) }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: `EngineError` from the registry, other than a drop, which becomes an `error` row as in id's.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "stagelight":
            scene.identityLight = 1 / Float(1 << step.number(0))
        case "vertex":
            let n = (0..<14).map { Self.float(step.field($0)) }
            vertices.append(
                SurfaceVertex(
                    position: Vector3(n[0], n[1], n[2]), normal: Vector3(n[3], n[4], n[5]),
                    texture: SIMD2(n[6], n[7]), lightmap: SIMD2(n[8], n[9]),
                    colour: SIMD4((10..<14).map { UInt8(step.number($0)) })))
        case "clearvertices": vertices = []
        case "entity":
            let n = (4..<15).map { Self.float(step.field($0)) }
            scene.entity = StageEntity(
                colour: SIMD4((0..<4).map { UInt8(step.number($0)) }), textureScroll: SIMD2(n[0], n[1]),
                ambientLight: Vector3(n[2], n[3], n[4]), directedLight: Vector3(n[5], n[6], n[7]),
                lightDirection: Vector3(n[8], n[9], n[10]))
        case "view":
            let n = (0..<6).map { Self.float(step.field($0)) }
            scene.viewOrigin = Vector3(n[0], n[1], n[2])
            scene.worldViewOrigin = Vector3(n[3], n[4], n[5])
        case "stage": return try stage(step)
        default: return try materials.run(step)
        }
        return []
    }

    /// Runs a `stage` step: finds the material and writes its stage's outputs.
    ///
    /// - Parameter step: The step: the material's name, lightmap index, time and stage number.
    /// - Returns: A `vertex` row for each vertex, `nostage` when the stage isn't drawn, or an `error` row.
    /// - Throws: `EngineError` other than a drop.
    private mutating func stage(_ step: ReferenceTrace.Step) throws -> [[String]] {
        guard var registry = materials.registry else { return [] }
        defer { materials.registry = registry }
        scene.time = Self.float(step.field(2))
        lastStage = nil
        var printed: [[String]] = []
        do {
            let handle = try registry.find(
                step.field(0), lightmap: LightmapSelection(rawIndex: step.number(1)), mipmapsRawImage: true)
            let material = registry[handle]
            printed = MaterialReplay.printed(registry.takeNotices())
            let index = step.number(3)
            guard index < material.unfoggedPassCount, index < material.stages.count else {
                return printed + [["nostage", ""]]
            }
            lastStage = (material.stages[index], material)
            let outputs = try StageMaths.compute(material.stages[index], of: material, vertices: vertices, scene: scene)
            return printed + outputs.enumerated().map { Self.row(number: $0.offset, $0.element) }
        } catch {
            guard case .drop(let message) = error else { throw error }
            return printed + MaterialReplay.printed(registry.takeNotices()) + [["error", message]]
        }
    }

    /// Returns a number read as `strtof` reads it.
    ///
    /// - Parameter text: The text.
    /// - Returns: The number, or 0 when the text isn't one.
    static func float(_ text: String) -> Float { Float(text) ?? 0 }

    /// Returns a `vertex` row: the number, the colour's four bytes and the coordinates' bits.
    ///
    /// - Parameters:
    ///   - number: The vertex's number.
    ///   - output: Its outputs.
    /// - Returns: The row.
    static func row(number: Int, _ output: StageVertex) -> [String] {
        let colour = (0..<4).map { Self.twoDigits(output.colour[$0]) }.joined()
        let coordinates = [output.texture0.x, output.texture0.y, output.texture1.x, output.texture1.y]
            .map(\.bitPattern.eightHexadecimalDigits)
        return ["vertex", ([String(number), colour] + coordinates).joined(separator: " ")]
    }

    /// Returns a byte as two lower-case hexadecimal digits, as `%02x` writes it.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: The digits.
    static func twoDigits(_ byte: UInt8) -> String {
        let digits = String(byte, radix: 16)
        return byte < 16 ? "0" + digits : digits
    }
}
