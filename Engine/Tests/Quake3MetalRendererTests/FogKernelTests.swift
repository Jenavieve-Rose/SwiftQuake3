// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The stage kernel's fog against the Swift reference, which is id's bit for bit (T11.4).
///
/// The scenes are those of `assets-fog.txt`: each `fogcoords` step runs the fog pass, and each `stage` step a
/// stage faded by its fog.
@Suite("Fog kernel", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct FogKernelTests {
    @Test("The fog pass's coordinates and faded stages are the reference's within 1e-4 and 1/255")
    func matchesReference() throws {
        let harness = try StageKernelTests.makeHarness()
        let trace = try ReferenceTrace(named: "assets-fog.txt")
        var replay = try FogReplay(trace)
        var passes = 0
        var stages = 0
        for step in trace.steps {
            _ = try replay.run(step)
            let vertices = replay.stages.vertices
            if step.verb == "fogcoords", let fog = replay.fog {
                let expected = StageMaths.fogPass(vertices, fog: fog)
                let program = StageProgram.fogPass(fog: fog, scene: replay.stages.scene, vertexCount: vertices.count)
                let outputs = try harness.run(program, vertices: vertices)
                for (index, (output, reference)) in zip(outputs, expected).enumerated() {
                    #expect(Self.colour(reference.colour) == output.colour, "\(step) vertex \(index)")
                    let difference = StageKernelTests.largest(output.texture0 - reference.texture0)
                    #expect(difference <= StageKernelTests.coordinateTolerance, "\(step) vertex \(index)")
                }
                passes += 1
            } else if step.verb == "stage", let (stage, material) = replay.stages.lastStage {
                let scene = replay.stages.scene
                let expected = try StageMaths.compute(stage, of: material, vertices: vertices, scene: scene)
                let program = try StageProgram(stage, of: material, scene: scene, vertexCount: vertices.count)
                let outputs = try harness.run(program, vertices: vertices)
                for (index, (output, reference)) in zip(outputs, expected).enumerated() {
                    let difference = StageKernelTests.largest(output.colour - Self.colour(reference.colour))
                    #expect(difference <= StageKernelTests.colourTolerance + 1e-6, "\(step) vertex \(index)")
                }
                stages += 1
            }
        }
        #expect(passes == 100)
        #expect(stages == 501)
    }

    /// Returns a colour's bytes as the kernel writes them, from 0 to 1.
    ///
    /// - Parameter bytes: The colour.
    /// - Returns: Each byte divided by 255.
    static func colour(_ bytes: SIMD4<UInt8>) -> SIMD4<Float> {
        SIMD4(Float(bytes.x), Float(bytes.y), Float(bytes.z), Float(bytes.w)) / 255
    }
}
