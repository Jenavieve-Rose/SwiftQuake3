// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Material pipelines (T9.3): every blend, alpha test and combination compiles, and each blend, depth state, cull
/// mode, combination and alpha test draws what id's `GL_State` and `GL_TexEnv` drew.
@Suite("Material pipelines", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct MaterialPipelineTests {
    /// The source factors id's `NameToSrcBlendMode` gives (`GLS_SRCBLEND_*`).
    static let sourceFactors: [BlendFactor] = [
        .zero, .one, .destinationColour, .oneMinusDestinationColour, .sourceAlpha, .oneMinusSourceAlpha,
        .destinationAlpha, .oneMinusDestinationAlpha, .sourceAlphaSaturated,
    ]

    /// The destination factors id's `NameToDstBlendMode` gives (`GLS_DSTBLEND_*`).
    static let destinationFactors: [BlendFactor] = [
        .zero, .one, .sourceColour, .oneMinusSourceColour, .sourceAlpha, .oneMinusSourceAlpha, .destinationAlpha,
        .oneMinusDestinationAlpha,
    ]

    /// Every blend a stage can have: none, then each pair of factors.
    static let blends: [(BlendFactor?, BlendFactor?)] =
        [(nil, nil)] + sourceFactors.flatMap { source in destinationFactors.map { (source, $0) } }

    /// The colour every blend test draws.
    static let source: SIMD4<Float> = [0.25, 0.5, 0.75, 0.6]

    /// The colour every blend test clears to.
    static let destination: SIMD4<Double> = [0.5, 0.25, 1, 0.4]

    /// Makes a renderer over a 1 × 1 offscreen surface.
    ///
    /// - Returns: The renderer.
    /// - Throws: `EngineError` when the setup fails.
    private func makeRenderer() throws -> MetalRenderer {
        let device = try #require(GPUSupport.device)
        return try MetalRenderer(
            device: device, surface: try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1)))
    }

    @Test("Every blend, alpha test and combination compiles, 876 pipelines")
    func everyKeyCompiles() throws {
        let pipelines = try MaterialPipelines(renderer: try makeRenderer())
        var keys: [PipelineKey] = []
        for (source, destination) in Self.blends {
            for alphaTest in [nil] + AlphaTest.allCases {
                for multitexture in [nil] + MultitextureCombine.allCases {
                    keys.append(
                        PipelineKey(
                            sourceBlend: source, destinationBlend: destination, alphaTest: alphaTest,
                            multitexture: multitexture))
                }
            }
        }
        try pipelines.prepare(keys)
        #expect(pipelines.count == 876)
        #expect(keys.allSatisfy { pipelines[$0] != nil })
    }

    @Test("Each blend gives OpenGL's result within 1/255")
    func blendsAsOpenGL() throws {
        let harness = try MaterialDrawHarness(renderer: try makeRenderer(), second: [255, 255, 255, 255])
        // The target holds the cleared colour in 8 bits.
        let destination = SIMD4<Float>((0..<4).map { Float(Self.destination[$0]) })
            .map8Bit()
        for (source, destinationFactor) in Self.blends {
            let key = PipelineKey(sourceBlend: source, destinationBlend: destinationFactor)
            let pixel = try harness.render(
                [MaterialDraw(key: key, depth: 0.5, colour: Self.source)], clear: Self.destination)
            let sourceWeight = Self.weight(source ?? .one, source: Self.source, destination: destination)
            let destinationWeight = Self.weight(
                destinationFactor ?? .zero, source: Self.source, destination: destination)
            let blended = key.blends ? Self.source * sourceWeight + destination * destinationWeight : Self.source
            let expected = blended.clamped(lowerBound: .zero, upperBound: .one)
            #expect(Self.difference(pixel, expected) <= 1, "\(key): \(pixel), expected \(expected * 255)")
        }
    }

    @Test("Each depth state passes and writes as OpenGL's depth test and mask")
    func depthStates() throws {
        let harness = try MaterialDrawHarness(renderer: try makeRenderer(), second: [255, 255, 255, 255])
        let wall = MaterialDraw(key: PipelineKey(), writesDepth: true, depth: 0.5, colour: [1, 0, 0, 1])
        for writesDepth in [false, true] {
            for test in [DepthTest.lessOrEqual, .equal, .disabled] {
                for depth: Float in [0.25, 0.5, 0.75] {
                    let probe = MaterialDraw(
                        key: PipelineKey(), writesDepth: writesDepth, depthTest: test, depth: depth,
                        colour: [0, 1, 0, 1])
                    // Drawn where the depth is still the wall's, and hidden by a probe that wrote 0.75.
                    let checker = MaterialDraw(key: PipelineKey(), depth: 0.6, colour: [0, 0, 1, 1])
                    let pixel = try harness.render([wall, probe, checker], clear: [0, 0, 0, 1])
                    let passes =
                        switch test {
                        case .lessOrEqual: depth <= 0.5
                        case .equal: depth == 0.5
                        case .disabled: true
                        }
                    // OpenGL writes no depth while its test is off.
                    let wrote = passes && writesDepth && test != .disabled
                    let checkerShows = wrote ? 0.6 <= depth : 0.6 <= 0.5
                    let expected: SIMD4<UInt8> =
                        checkerShows ? [0, 0, 255, 255] : passes ? [0, 255, 0, 255] : [255, 0, 0, 255]
                    #expect(pixel == expected, "write \(writesDepth), \(test), depth \(depth)")
                }
            }
        }
    }

    @Test("Each culling hides the faces id's GL_Cull hid")
    func culling() throws {
        let harness = try MaterialDrawHarness(renderer: try makeRenderer(), second: [255, 255, 255, 255])
        for culling in [MaterialDefinition.Culling.back, .front, .none] {
            for isClockwise in [true, false] {
                let draw = MaterialDraw(
                    key: PipelineKey(), culling: culling, isClockwise: isClockwise, depth: 0.5, colour: [1, 1, 1, 1])
                let pixel = try harness.render([draw], clear: [0, 0, 0, 1])
                // Clockwise is Quake's front; `.back` is CT_FRONT_SIDED, which draws only fronts.
                let shows =
                    switch culling {
                    case .back: isClockwise
                    case .front: !isClockwise
                    case .none: true
                    }
                #expect(
                    pixel == (shows ? [255, 255, 255, 255] : [0, 0, 0, 255]), "\(culling), clockwise \(isClockwise)")
            }
        }
    }

    @Test("A second texture is multiplied or added as GL_MODULATE and GL_ADD")
    func multitexture() throws {
        let harness = try MaterialDrawHarness(renderer: try makeRenderer(), second: [128, 64, 255, 255])
        let colour: SIMD4<Float> = [0.5, 1, 0.25, 1]
        let second = SIMD4<Float>(128, 64, 255, 255) / 255
        let cases: [(MultitextureCombine?, SIMD4<Float>)] = [
            (nil, colour), (.modulate, colour * second),
            (
                .add,
                SIMD4(
                    (SIMD3(colour.x, colour.y, colour.z) + SIMD3(second.x, second.y, second.z)).clamped(
                        lowerBound: .zero, upperBound: .one), 1)
            ),
        ]
        for (combine, expected) in cases {
            let draw = MaterialDraw(key: PipelineKey(multitexture: combine), depth: 0.5, colour: colour)
            let pixel = try harness.render([draw], clear: [0, 0, 0, 1])
            #expect(Self.difference(pixel, expected) <= 1, "\(String(describing: combine))")
        }
    }

    @Test("Each alpha test drops the fragments glAlphaFunc dropped")
    func alphaTests() throws {
        let harness = try MaterialDrawHarness(renderer: try makeRenderer(), second: [255, 255, 255, 255])
        for test in [nil] + AlphaTest.allCases {
            for alpha: Float in [0, 0.4, 0.6] {
                let draw = MaterialDraw(key: PipelineKey(alphaTest: test), depth: 0.5, colour: [1, 1, 1, alpha])
                let pixel = try harness.render([draw], clear: [0, 0, 0, 1])
                let passes =
                    switch test {
                    case nil: true
                    case .greaterThanZero: alpha > 0
                    case .lessThanHalf: alpha < 0.5
                    case .atLeastHalf: alpha >= 0.5
                    }
                #expect((pixel.x == 255) == passes, "\(String(describing: test)), alpha \(alpha)")
            }
        }
    }

    /// Returns the largest difference between a pixel's channels and a colour's, in steps of 1/255.
    ///
    /// - Parameters:
    ///   - pixel: The pixel, each channel 0 to 255.
    ///   - expected: The colour, each channel 0 to 1.
    /// - Returns: The largest difference of a channel.
    static func difference(_ pixel: SIMD4<UInt8>, _ expected: SIMD4<Float>) -> Float {
        (0..<4).map { abs(Float(pixel[$0]) - (expected[$0] * 255).rounded()) }.max() ?? 0
    }

    /// Returns what a blend factor multiplies a colour by, per channel (`glBlendFunc`).
    ///
    /// - Parameters:
    ///   - factor: The factor.
    ///   - source: The colour drawn.
    ///   - destination: The colour in the target.
    /// - Returns: The weight of each channel.
    static func weight(_ factor: BlendFactor, source: SIMD4<Float>, destination: SIMD4<Float>) -> SIMD4<Float> {
        switch factor {
        case .zero: .zero
        case .one: .one
        case .sourceColour: source
        case .oneMinusSourceColour: .one - source
        case .destinationColour: destination
        case .oneMinusDestinationColour: .one - destination
        case .sourceAlpha: SIMD4(repeating: source.w)
        case .oneMinusSourceAlpha: SIMD4(repeating: 1 - source.w)
        case .destinationAlpha: SIMD4(repeating: destination.w)
        case .oneMinusDestinationAlpha: SIMD4(repeating: 1 - destination.w)
        case .sourceAlphaSaturated:
            SIMD4(repeating: min(source.w, 1 - destination.w)).replacing(with: 1, where: [false, false, false, true])
        }
    }
}

extension SIMD4<Float> {
    /// Returns the colour as an 8-bit target stores it: each channel rounded to a multiple of 1/255.
    ///
    /// - Returns: The rounded colour.
    fileprivate func map8Bit() -> SIMD4<Float> {
        SIMD4(
            (x * 255).rounded() / 255, (y * 255).rounded() / 255, (z * 255).rounded() / 255, (w * 255).rounded() / 255)
    }
}
