// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Testing
import simd

@testable import Quake3MetalRenderer

/// Volumetric fog's froxel volume (14F.5, doc D-21, T14F.2).
///
/// A plain volume, unlit, gathers id's opacity curve along every ray; on a retail map with lights and the sun, the
/// GPU's injected and integrated grids equal the Swift reference's within half precision.
@Suite("Froxel volume", .serialized)
struct FroxelVolumeTests {
    /// The map: CTF with fog pools, a sun and room for lights.
    static let map = "maps/q3ctf3.bsp"

    @Test(
        "A plain volume gathers id's opacity curve along every ray, and an unlit glowing fog its own colour",
        arguments: [false, true])
    func plainVolumeFollowsIdCurve(hasHaze: Bool) {
        let fog = FogVolume(
            bounds: Bounds(minimum: Vector3(200, -300, -300), maximum: Vector3(900, 300, 300)),
            colour: SIMD3(0.5, 0.4, 0.3), distanceToOpaque: 500, glows: true)
        // Haze doesn't glow, so unlit it adds no colour and only hides what is behind it.
        let fogs = hasHaze ? [fog, MetalSceneRenderer.haze(opaqueAt: 4096)] : [fog]
        let view = FroxelView(
            origin: Vector3(0, 10, -20), axis: Axis(Angles(pitch: 10, yaw: 5, roll: 0)), tangents: SIMD2(1, 0.75))
        var uniforms = FroxelUniforms()
        uniforms.setView(view, previous: nil)
        uniforms.counts = SIMD4(UInt32(fogs.count), 0, 0, 0)
        let inputs = FroxelReference.Inputs(
            uniforms: uniforms, fogs: fogs.map(FroxelFog.init), lights: [], grid: [],
            shadows: FroxelShadowLookup(sun: { _ in 1 }, light: { _, _ in 1 }))
        var worst: Float = 0
        var fogged = 0
        for (column, row) in [(0, 0), (80, 45), (159, 89), (20, 70), (130, 10), (100, 50)] {
            let injected = (0..<FroxelGrid.depth).map {
                FroxelReference.inject(column: column, row: row, slice: $0, inputs: inputs)
            }
            let integrated = FroxelReference.integrate(injected)
            let ray = FroxelReference.ray(column: column, row: row, uniforms: uniforms)
            for (slice, value) in integrated.enumerated() {
                let depth = FroxelGrid.depth(ofSlice: Float(slice + 1), near: FroxelGrid.near, far: FroxelGrid.far)
                let optical = FogVolumeMaths.opticalDepth(
                    from: view.origin, to: view.origin + ray * depth, through: fogs)
                let opacity = FogVolumeMaths.opacity(of: optical)
                let glow = fog.colour * opacity
                if hasHaze {
                    // The box's share of each slice changes along the ray: its glow is at most the box's colour.
                    worst = max(worst, abs(value.w - opacity))
                    #expect(all(value.xyz .>= 0) && all(value.xyz .<= glow + 1e-5))
                } else {
                    worst = max(worst, abs(value.w - opacity), simd_length(value.xyz - glow))
                }
                fogged += opacity > 0 ? 1 : 0
            }
        }
        #expect(fogged > 100, "\(fogged) slices behind fog")
        #expect(worst < 1e-5, "largest difference \(worst)")
    }

    @Test(
        "The GPU's grids equal the Swift reference's on a retail map with lights, the sun and their shadows",
        arguments: [Float(0), 4096])
    func gpuMatchesReference(haze: Float) throws {
        let probe = try WorldViewProbe(map: Self.map, width: 320, height: 240)
        probe.scene.worldSettings.fogHaze = haze
        try PixelFogWorldTests.reload(probe, map: Self.map, fog: .volumetric)
        #expect(probe.scene.planner?.volumetric?.hasHaze == (haze > 0))
        let world = try #require(probe.scene.world)
        let volume = try #require(probe.scene.encoder.fogVolume)
        let shadows = try #require(probe.scene.encoder.fogShadows)
        let fog = try #require(world.fogs.dropFirst().first)
        let view = PixelFogWorldTests.view(into: fog)
        let centre = (fog.bounds.minimum + fog.bounds.maximum) / 2
        let lights = [
            DynamicLight(origin: centre, radius: 300, colour: Vector3(1, 0.6, 0.3), isAdditive: false),
            DynamicLight(
                origin: view.origin + Vector3(64, 32, 0), radius: 250, colour: Vector3(0.3, 0.5, 1), isAdditive: false),
        ]
        _ = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000, lights: lights)
        let uniforms = try #require(volume.lastUniforms)
        #expect(volume.framesEncoded == 1 && uniforms.previousOrigin.w == 0 && uniforms.sunDirection.w == 1)
        #expect(volume.lastLights.count == 2 && volume.lastLights.allSatisfy { $0.colour.w >= 0 })
        let renderer = probe.scene.renderer
        let injected = try VolumeReadback.values(of: volume.injected[1 - volume.currentGrid], renderer: renderer)
        let integrated = try VolumeReadback.values(of: volume.integrated, renderer: renderer)
        let hazes = haze > 0 ? [MetalSceneRenderer.haze(opaqueAt: haze)] : []
        let inputs = FroxelReference.Inputs(
            uniforms: uniforms, fogs: (world.fogs.dropFirst().map { FogVolume(fog: $0) } + hazes).map(FroxelFog.init),
            lights: volume.lastLights, grid: FroxelVolume.gridPoints(of: world.lightGrid),
            shadows: try Self.lookup(shadows, uniforms: uniforms, lights: volume.lastLights, renderer: renderer))
        try Self.compareInjected(injected, inputs: inputs)
        Self.compareIntegrated(integrated, injected: injected)
    }

    /// Checks the GPU's injected grid against the reference at every other column and row, all slices.
    ///
    /// Shadow tests at a texel's edge may go either way, and a froxel that only grazes a fog box may differ in its
    /// last bits; a small share of froxels may differ by more than half precision's rounding. To show the frame
    /// exercised the dynamic lights and the shadows, it also counts the froxels the reference lights differently
    /// without the dynamic lights, and without any shadows.
    ///
    /// - Parameters:
    ///   - injected: The GPU's injected grid, read back.
    ///   - inputs: What the kernel read.
    /// - Throws: Nothing; `#expect` records the results.
    static func compareInjected(_ injected: [SIMD4<Float>], inputs: FroxelReference.Inputs) throws {
        var unlit = inputs
        unlit.lights = []
        unlit.uniforms.counts.y = 0
        var unshadowed = inputs
        unshadowed.shadows = FroxelShadowLookup(sun: { _ in 1 }, light: { _, _ in 1 })
        var fogged = 0
        var lit = 0
        var shadowed = 0
        var differing = 0
        for slice in 0..<FroxelGrid.depth {
            for row in stride(from: 0, to: FroxelGrid.height, by: 2) {
                for column in stride(from: 0, to: FroxelGrid.width, by: 2) {
                    let expected = FroxelReference.halfPrecision(
                        FroxelReference.inject(column: column, row: row, slice: slice, inputs: inputs))
                    let actual = injected[index(column: column, row: row, slice: slice)]
                    let tolerance = simd_abs(expected) * 2e-3 + 1e-6
                    if expected.w > 0 {
                        fogged += 1
                        let darker = FroxelReference.halfPrecision(
                            FroxelReference.inject(column: column, row: row, slice: slice, inputs: unlit))
                        lit += any(simd_abs(darker - expected) .> tolerance) ? 1 : 0
                        let brighter = FroxelReference.halfPrecision(
                            FroxelReference.inject(column: column, row: row, slice: slice, inputs: unshadowed))
                        shadowed += any(simd_abs(brighter - expected) .> tolerance) ? 1 : 0
                    }
                    differing += any(simd_abs(actual - expected) .> tolerance) ? 1 : 0
                }
            }
        }
        #expect(fogged > 10_000 && lit > fogged / 10, "\(fogged) fogged froxels, \(lit) lit by the dynamic lights")
        #expect(shadowed > fogged / 100, "\(shadowed) of \(fogged) fogged froxels in a shadow")
        #expect(differing <= fogged / 200, "\(differing) of \(fogged) fogged froxels differ")
    }

    /// Checks the GPU's integrated grid against the reference's integration of the GPU's own injected grid.
    ///
    /// - Parameters:
    ///   - integrated: The GPU's integrated grid, read back.
    ///   - injected: The GPU's injected grid, read back.
    static func compareIntegrated(_ integrated: [SIMD4<Float>], injected: [SIMD4<Float>]) {
        var differing = 0
        var opaque = 0
        for row in 0..<FroxelGrid.height {
            for column in 0..<FroxelGrid.width {
                let indices = (0..<FroxelGrid.depth).map { index(column: column, row: row, slice: $0) }
                let expected = FroxelReference.integrate(indices.map { injected[$0] })
                for (value, place) in zip(expected, indices) {
                    let tolerance = simd_abs(value) * 2e-3 + 1e-4
                    differing += any(simd_abs(integrated[place] - value) .> tolerance) ? 1 : 0
                }
                opaque += (expected.last?.w ?? 0) > 0.5 ? 1 : 0
            }
        }
        #expect(opaque > 100, "\(opaque) columns more than half opaque")
        #expect(differing <= FroxelGrid.width * FroxelGrid.height * FroxelGrid.depth / 1_000, "\(differing) differ")
    }

    /// Returns the shadow lookup the kernel used, from the frame's maps read back.
    ///
    /// - Parameters:
    ///   - shadows: The world's shadow maps.
    ///   - uniforms: The frame's uniforms.
    ///   - lights: The frame's lights, those with maps first.
    ///   - renderer: The renderer that drew the maps.
    /// - Returns: The lookup, through ``FroxelShadows``.
    /// - Throws: `EngineError.fatal` when a read-back fails.
    static func lookup(
        _ shadows: ShadowMaps, uniforms: FroxelUniforms, lights: [FroxelLight], renderer: MetalRenderer
    ) throws -> FroxelShadowLookup {
        let world = try shadows.worldMap.map { try ShadowReadback.depths(of: $0, renderer: renderer) } ?? []
        let moving = try shadows.movingMap.map { try ShadowReadback.depths(of: $0, renderer: renderer) } ?? []
        let layers = try shadows.lightMaps.map { try ShadowReadback.depths(of: $0, renderer: renderer) } ?? []
        let views =
            [uniforms.sunMoving]
            + lights.filter { $0.colour.w >= 0 }.sorted { $0.colour.w < $1.colour.w }
            .flatMap { LightProjection(origin: $0.origin.xyz, radius: $0.origin.w).faces }
        let (worldSize, movingSize, lightSize) =
            (SunSetup.worldResolution, SunSetup.movingResolution, ShadowMaps.lightResolution)
        return FroxelShadowLookup(
            sun: { point in
                FroxelShadows.sun(
                    point, uniforms: uniforms, worldSize: worldSize, movingSize: movingSize,
                    world: { world[$0.y * worldSize + $0.x] }, moving: { moving[$0.y * movingSize + $0.x] })
            },
            light: { light, point in
                FroxelShadows.light(
                    light, at: point, uniforms: uniforms, views: views, size: lightSize,
                    depth: { texel, layer in layers[(layer * lightSize + texel.y) * lightSize + texel.x] })
            })
    }

    /// Returns a froxel's place in a grid read back by ``VolumeReadback``.
    ///
    /// - Parameters:
    ///   - column: The froxel's column.
    ///   - row: Its row.
    ///   - slice: Its slice.
    /// - Returns: The index.
    static func index(column: Int, row: Int, slice: Int) -> Int {
        (slice * FroxelGrid.height + row) * FroxelGrid.width + column
    }
}
