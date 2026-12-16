// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's fog maths, run by the steps of `assets-fog.txt` and written as the rows `Reference/id/assets_fog.c`
/// writes for id's `RB_CalcFogTexCoords` and `R_FogFactor`.
///
/// `fog` makes a fog volume as id's `R_LoadFogs` does; `fogview` and `fogentity` set the view and the batch's
/// space; `fognum` picks the fog the next steps are in; `fogcoords` writes each vertex's fog colour, coordinates
/// and density. Every other step is a ``StageReplay``'s, whose `stage` steps then fade by the fog as id's
/// `ComputeColors` does.
///
/// ```swift
/// var replay = try FogReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct FogReplay {
    /// A fog volume as the steps made it.
    struct Volume {
        /// The fog's colour bytes (`colorInt`).
        var colour: SIMD4<UInt8>

        /// The texture-coordinate scale, `1 / (8 · depthForOpaque)` with the depth at least 1 (`tcScale`).
        var distanceScale: Float

        /// The visible side as a plane facing into the fog, or `nil` for none (`surface`).
        var surface: SIMD4<Float>?
    }

    /// The replay that holds the materials, the vertices and the scene.
    var stages: StageReplay

    /// The fog volumes by number.
    private var volumes: [Int: Volume] = [:]

    /// The viewer's origin.
    private var viewOrigin = Vector3.zero

    /// The viewer's axes.
    private var viewAxis = Axis.identity

    /// The entity whose space the batch is in, or `nil` for the world's.
    private var entity: RenderEntity?

    /// The fog the next steps are in; 0 for none.
    private var fogNumber = 0

    /// Creates a replay whose files are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws { stages = try StageReplay(trace) }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: `EngineError` from the stage replay.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let numbers = { (range: Range<Int>) in range.map { StageReplay.float(step.field($0)) } }
        switch step.verb {
        case "fog":
            let n = numbers(5..<11)
            let depth = max(n[0], 1)
            volumes[step.number(0)] = Volume(
                colour: SIMD4((1..<5).map { UInt8(step.number($0)) }), distanceScale: 1 / (depth * 8),
                surface: step.number(6) == 0 ? nil : SIMD4(Vector3.zero - Vector3(n[2], n[3], n[4]), -n[5]))
        case "fogview":
            let n = numbers(0..<12)
            viewOrigin = Vector3(n[0], n[1], n[2])
            viewAxis = Axis(
                forward: Vector3(n[3], n[4], n[5]), left: Vector3(n[6], n[7], n[8]), up: Vector3(n[9], n[10], n[11]))
            entity = nil
        case "fogentity":
            if step.field(0) == "world" {
                entity = nil
            } else {
                let n = numbers(0..<12)
                var made = RenderEntity()
                made.origin = Vector3(n[0], n[1], n[2])
                made.axis = Axis(
                    forward: Vector3(n[3], n[4], n[5]), left: Vector3(n[6], n[7], n[8]),
                    up: Vector3(n[9], n[10], n[11]))
                entity = made
            }
        case "fognum": fogNumber = step.number(0)
        case "fogcoords": return coordinates()
        case "stage":
            stages.scene.fog = fog
            stages.scene.viewOrigin = orientation.viewOrigin
            stages.scene.worldViewOrigin = viewOrigin
            return try stages.run(step)
        default: return try stages.run(step)
        }
        return []
    }

    /// The batch's space: the world's, or the entity's.
    var orientation: Orientation {
        entity.map { Orientation(entity: $0, viewOrigin: viewOrigin) } ?? .world(viewOrigin: viewOrigin)
    }

    /// The fog the batch is in, worked out for its space and the view, or `nil` when the fog number is 0.
    var fog: FogVectors? {
        guard fogNumber != 0 else { return nil }
        let volume = volumes[fogNumber] ?? Volume(colour: .zero, distanceScale: 0, surface: nil)
        return FogVectors(
            colour: volume.colour, distanceScale: volume.distanceScale, surface: volume.surface,
            orientation: orientation, viewOrigin: viewOrigin, viewAxis: viewAxis)
    }

    /// Returns the `fogcoord` rows: each vertex's fog colour, coordinates and density.
    ///
    /// - Returns: One row for each vertex.
    private func coordinates() -> [[String]] {
        let fog =
            fog
            ?? FogVectors(
                colour: .zero, distanceScale: 0, surface: nil, orientation: orientation, viewOrigin: viewOrigin,
                viewAxis: viewAxis)
        let outputs = StageMaths.fogPass(stages.vertices, fog: fog)
        return outputs.enumerated().map { number, output in
            let colour = (0..<4).map { StageReplay.twoDigits(output.colour[$0]) }.joined()
            let numbers = [
                output.texture0.x, output.texture0.y, FogTable.factor(s: output.texture0.x, t: output.texture0.y),
            ]
            .map(\.bitPattern.eightHexadecimalDigits)
            return ["fogcoord", ([String(number), colour] + numbers).joined(separator: " ")]
        }
    }
}
