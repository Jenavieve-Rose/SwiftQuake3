// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The deform kernel against the Swift reference (chunk 11.7, design doc D-19).
///
/// Each material of the deform trace is split as the planner splits it: the deforms up to the last that rebuilds
/// quads run in ``DeformMaths`` on the CPU, the rest in the `deformVertices` kernel. The result must be the
/// reference's, which the deform trace holds equal to id's, within a tolerance. On Apple silicon it is equal:
/// the kernel rounds every operation as the reference does.
@Suite("Deform kernel", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct DeformKernelTests {
    /// The furthest a position may be from the reference's, in world units.
    static let positionTolerance: Float = 1e-3

    /// The furthest a normal's component may be from the reference's.
    static let normalTolerance: Float = 1e-5

    @Test("Every material of the deform trace, split between CPU and GPU, is the reference's within tolerance")
    func matchesReference() throws {
        let device = try #require(GPUSupport.device)
        let renderer = try MetalRenderer(
            device: device, surface: try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1)))
        let harness = try StageKernelHarness(renderer: renderer)
        let trace = try ReferenceTrace(named: "assets-deforms.txt")
        var replay = try DeformReplay(trace)
        var compared = 0
        var refused = 0
        for step in trace.steps {
            _ = try replay.run(step)
            guard step.verb == "deform", let material = replay.lastMaterial else { continue }
            let deforms = material.deforms
            var notices: [ConsoleNotice] = []
            var expected = replay.stages.vertices
            var expectedIndexes = replay.indexes
            do {
                try DeformMaths.deform(
                    &expected, indexes: &expectedIndexes, deforms: deforms[...], material: material.name,
                    scene: replay.scene, notices: &notices)
            } catch {
                // The reference stopped the game; packing the deforms for the GPU must stop it the same way.
                #expect(throws: error) {
                    try DeformProgram(
                        deforms[...], material: material.name, scene: replay.scene, vertexCount: expected.count)
                }
                refused += 1
                continue
            }
            let split = DeformMaths.cpuCount(deforms)
            var vertices = replay.stages.vertices
            var indexes = replay.indexes
            try DeformMaths.deform(
                &vertices, indexes: &indexes, deforms: deforms[..<split], material: material.name,
                scene: replay.scene, notices: &notices)
            if split < deforms.count {
                let program = try DeformProgram(
                    deforms[split...], material: material.name, scene: replay.scene, vertexCount: vertices.count)
                vertices = try harness.run(program, vertices: vertices)
            }
            #expect(indexes == expectedIndexes, "\(step)")
            for (index, (output, reference)) in zip(vertices, expected).enumerated() {
                let position = Self.largest(output.point - reference.point)
                let normal = Self.largest(output.direction - reference.direction)
                #expect(position <= Self.positionTolerance, "\(step) vertex \(index)")
                #expect(normal <= Self.normalTolerance, "\(step) vertex \(index)")
                #expect(output.texture == reference.texture && output.colour == reference.colour, "\(step)")
            }
            compared += 1
        }
        #expect(compared == 265)
        #expect(refused == 13)
    }

    /// Returns the largest absolute component of a difference.
    ///
    /// - Parameter difference: The difference.
    /// - Returns: The largest component's magnitude.
    private static func largest(_ difference: Vector3) -> Float {
        max(abs(difference.x), max(abs(difference.y), abs(difference.z)))
    }
}
