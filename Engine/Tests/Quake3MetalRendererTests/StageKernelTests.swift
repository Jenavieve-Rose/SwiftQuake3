// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The stage kernel against the Swift reference (T9.4) and the shared structures' layouts (T9.5).
@Suite("Stage kernel", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct StageKernelTests {
    /// The furthest a colour channel may be from the reference's: one step of a byte.
    static let colourTolerance: Float = 1 / 255

    /// The furthest a texture coordinate may be from the reference's.
    static let coordinateTolerance: Float = 1e-4

    /// Makes a harness over a renderer with a 1 × 1 offscreen surface.
    ///
    /// - Returns: The harness.
    /// - Throws: `EngineError` when the setup fails.
    static func makeHarness() throws -> StageKernelHarness {
        let device = try #require(GPUSupport.device)
        let renderer = try MetalRenderer(
            device: device, surface: try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1)))
        return try StageKernelHarness(renderer: renderer)
    }

    @Test("Every stage of the trace, at every fixed time, is the reference's within 1/255 and 1e-4")
    func matchesReference() throws {
        let harness = try Self.makeHarness()
        let trace = try ReferenceTrace(named: "assets-stages.txt")
        var replay = try StageReplay(trace)
        var compared = 0
        var refused = 0
        for step in trace.steps {
            _ = try replay.run(step)
            guard step.verb == "stage", let (stage, material) = replay.lastStage else { continue }
            let expected: [StageVertex]
            do {
                expected = try StageMaths.compute(stage, of: material, vertices: replay.vertices, scene: replay.scene)
            } catch {
                // The reference stopped the game; packing the stage for the GPU must stop it the same way.
                #expect(throws: error) {
                    try StageProgram(stage, of: material, scene: replay.scene, vertexCount: replay.vertices.count)
                }
                refused += 1
                continue
            }
            let program = try StageProgram(
                stage, of: material, scene: replay.scene, vertexCount: replay.vertices.count)
            let outputs = try harness.run(program, vertices: replay.vertices)
            for (index, (output, reference)) in zip(outputs, expected).enumerated() {
                let bytes = reference.colour
                let colour = SIMD4(Float(bytes.x), Float(bytes.y), Float(bytes.z), Float(bytes.w)) / 255
                let place = "\(step) vertex \(index)"
                #expect(output.position == replay.vertices[index].position, "\(place)")
                #expect(Self.largest(output.colour - colour) <= Self.colourTolerance + 1e-6, "\(place)")
                #expect(Self.largest(output.texture0 - reference.texture0) <= Self.coordinateTolerance, "\(place)")
                #expect(Self.largest(output.texture1 - reference.texture1) <= Self.coordinateTolerance, "\(place)")
            }
            compared += 1
        }
        #expect(compared == 1270)
        #expect(refused == 84)
    }

    @Test("The Swift mirrors of the shared shader structures match the shader's layout")
    func structureLayouts() throws {
        let layout = try Self.makeHarness().shaderLayout()
        let swift: [Int?] =
            [
                MemoryLayout<MaterialVertex>.stride, MemoryLayout<MaterialVertex>.alignment,
                MemoryLayout<MaterialVertex>.offset(of: \.position),
                MemoryLayout<MaterialVertex>.offset(of: \.texture0),
                MemoryLayout<MaterialVertex>.offset(of: \.texture1), MemoryLayout<MaterialVertex>.offset(of: \.colour),
                MemoryLayout<MaterialUniforms>.stride, MemoryLayout<MaterialUniforms>.alignment,
                MemoryLayout<MaterialUniforms>.offset(of: \.clipFromWorld),
                MemoryLayout<SurfaceVertex>.stride, MemoryLayout<SurfaceVertex>.alignment,
                MemoryLayout<SurfaceVertex>.offset(of: \.position), MemoryLayout<SurfaceVertex>.offset(of: \.normal),
                MemoryLayout<SurfaceVertex>.offset(of: \.texture), MemoryLayout<SurfaceVertex>.offset(of: \.lightmap),
                MemoryLayout<SurfaceVertex>.offset(of: \.colour),
                MemoryLayout<StageModifier>.stride, MemoryLayout<StageModifier>.alignment,
                MemoryLayout<StageModifier>.offset(of: \.values), MemoryLayout<StageModifier>.offset(of: \.translation),
                MemoryLayout<StageModifier>.offset(of: \.kind), MemoryLayout<StageModifier>.offset(of: \.function),
                MemoryLayout<StageBundle>.stride, MemoryLayout<StageBundle>.alignment,
                MemoryLayout<StageBundle>.offset(of: \.vectorS), MemoryLayout<StageBundle>.offset(of: \.vectorT),
                MemoryLayout<StageBundle>.offset(of: \.coordinates),
                MemoryLayout<StageBundle>.offset(of: \.modifierCount),
                MemoryLayout<StageBundle>.offset(of: \.modifiers),
            ] + Self.programLayout()
        #expect(layout == swift.map { $0 ?? -1 })
    }

    /// Returns the Swift layout of ``StageProgram``: its stride, alignment and every field's offset.
    ///
    /// Then those of ``ScreenUniforms``, ``TextureWindow``, ``DeformStep`` and ``DeformProgram``, and last the
    /// offsets of ``StageProgram``'s fog fields, ``MaterialUniforms``'s clip plane and ``StageProgram``'s
    /// per-pixel fog flag.
    ///
    /// - Returns: 46 values, in the order `shaderLayouts` writes them.
    private static func programLayout() -> [Int?] {
        typealias Layout = MemoryLayout<StageProgram>
        return [
            Layout.stride, Layout.alignment, Layout.offset(of: \.colourWave), Layout.offset(of: \.alphaWave),
            Layout.offset(of: \.viewOrigin), Layout.offset(of: \.worldViewOrigin), Layout.offset(of: \.ambientLight),
            Layout.offset(of: \.directedLight), Layout.offset(of: \.lightDirection), Layout.offset(of: \.entityScroll),
            Layout.offset(of: \.time), Layout.offset(of: \.identityLight), Layout.offset(of: \.portalRange),
            Layout.offset(of: \.colourKind), Layout.offset(of: \.colourFunction), Layout.offset(of: \.alphaKind),
            Layout.offset(of: \.alphaFunction), Layout.offset(of: \.constantColour),
            Layout.offset(of: \.entityColour), Layout.offset(of: \.vertexCount), Layout.offset(of: \.bundles),
            MemoryLayout<ScreenUniforms>.stride, MemoryLayout<ScreenUniforms>.alignment,
            MemoryLayout<ScreenUniforms>.offset(of: \.ramp) ?? -1,
            MemoryLayout<TextureWindow>.stride, MemoryLayout<TextureWindow>.alignment,
            MemoryLayout<TextureWindow>.offset(of: \.transform) ?? -1,
            MemoryLayout<TextureWindow>.offset(of: \.bounds) ?? -1,
            MemoryLayout<DeformStep>.stride, MemoryLayout<DeformStep>.alignment,
            MemoryLayout<DeformStep>.offset(of: \.values) ?? -1, MemoryLayout<DeformStep>.offset(of: \.more) ?? -1,
            MemoryLayout<DeformStep>.offset(of: \.kind) ?? -1, MemoryLayout<DeformStep>.offset(of: \.table) ?? -1,
            MemoryLayout<DeformProgram>.stride, MemoryLayout<DeformProgram>.alignment,
            MemoryLayout<DeformProgram>.offset(of: \.steps) ?? -1,
            MemoryLayout<DeformProgram>.offset(of: \.stepCount) ?? -1,
            MemoryLayout<DeformProgram>.offset(of: \.vertexCount) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogDistance) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogDepth) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogColour) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogEyeDepth) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogKind) ?? -1,
            MemoryLayout<MaterialUniforms>.offset(of: \.clipPlane) ?? -1,
            MemoryLayout<StageProgram>.offset(of: \.fogPerPixel) ?? -1,
        ] + volumeLayout()
    }

    /// Returns the Swift layout of the froxel volume's structures, ``FroxelUniforms``, ``FroxelFog`` and
    /// ``FroxelLight``, and of the model shadows' ``ModelShadowData``: each's stride, alignment and every field's
    /// offset.
    ///
    /// - Returns: 34 values, in the order `shaderLayouts` writes them after ``StageProgram/fogPerPixel``.
    private static func volumeLayout() -> [Int] {
        [
            MemoryLayout<FroxelUniforms>.stride, MemoryLayout<FroxelUniforms>.alignment,
            MemoryLayout<FroxelUniforms>.offset(of: \.sunWorld) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.sunMoving) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.origin) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.forward) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.left) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.up) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.previousOrigin) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.previousForward) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.previousLeft) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.previousUp) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.sunDirection) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.sunLight) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.shadowBias) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.weights) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.gridOrigin) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.gridInverseCell) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.gridSize) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.counts) ?? -1,
            MemoryLayout<FroxelUniforms>.offset(of: \.jitter) ?? -1,
            MemoryLayout<FroxelFog>.stride, MemoryLayout<FroxelFog>.alignment,
            MemoryLayout<FroxelFog>.offset(of: \.minimum) ?? -1,
            MemoryLayout<FroxelFog>.offset(of: \.maximum) ?? -1,
            MemoryLayout<FroxelFog>.offset(of: \.colour) ?? -1,
            MemoryLayout<FroxelLight>.stride, MemoryLayout<FroxelLight>.alignment,
            MemoryLayout<FroxelLight>.offset(of: \.origin) ?? -1,
            MemoryLayout<FroxelLight>.offset(of: \.colour) ?? -1,
            MemoryLayout<ModelShadowData>.stride, MemoryLayout<ModelShadowData>.alignment,
            MemoryLayout<ModelShadowData>.offset(of: \.mapFromWorld) ?? -1,
            MemoryLayout<ModelShadowData>.offset(of: \.parameters) ?? -1,
        ]
    }

    /// Returns the largest absolute component of a difference.
    ///
    /// - Parameter difference: The difference.
    /// - Returns: Its largest component, without sign.
    static func largest<Vector: SIMD>(_ difference: Vector) -> Vector.Scalar
    where Vector.Scalar: FloatingPoint {
        difference.indices.map { abs(difference[$0]) }.max() ?? 0
    }
}
