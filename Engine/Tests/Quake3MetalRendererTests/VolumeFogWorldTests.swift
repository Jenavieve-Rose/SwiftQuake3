// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// Surfaces drawn through volumetric fog's froxel volume (`r_fog 2`, 14F.6, doc D-21): part of T14F.4 and T14F.5.
///
/// The Swift reference of a pixel's fog gives id's opacity for the exact optical depth along its ray, and the
/// fogs' own colour where the grid gathered nothing. On retail maps with fog, the views of
/// ``PixelFogWorldTests`` draw under Metal validation with their fogged batches reading the volume, and differ
/// from per-pixel fog (`r_fog 1`) only there; a map without fog draws id's frames exactly; and `com_parallel` 0
/// and 1 draw the same pixels. The frames are written to `Reference/captures` (`fog-<map>-<n>-volume.tga`) for
/// the owner's hand check.
@Suite("Volumetric fog on surfaces", .serialized)
struct VolumeFogWorldTests {
    /// Returns the uniforms of a view a little above a fog box, looking into it.
    ///
    /// - Parameter fogCount: The number of fogs the uniforms count.
    /// - Returns: The uniforms.
    static func uniforms(fogCount: Int) -> FroxelUniforms {
        let view = FroxelView(
            origin: Vector3(0, 10, 40), axis: Axis(Angles(pitch: 20, yaw: 5, roll: 0)), tangents: SIMD2(1, 0.75))
        var uniforms = FroxelUniforms()
        uniforms.setView(view, previous: nil)
        uniforms.counts = SIMD4(UInt32(fogCount), 0, 0, 0)
        return uniforms
    }

    @Test("A pixel's fog has id's opacity for its exact optical depth, and the fogs' colour where the grid is empty")
    func referenceFollowsIdCurve() {
        let fog = FogVolume(
            bounds: Bounds(minimum: Vector3(100, -300, -300), maximum: Vector3(900, 300, 0)),
            colour: SIMD3(0.5, 0.4, 0.3), distanceToOpaque: 400, glows: true)
        let uniforms = Self.uniforms(fogCount: 1)
        var fogged = 0
        for x in stride(from: Float(-0.9), through: 0.9, by: 0.3) {
            for y in stride(from: Float(-0.9), through: 0.9, by: 0.3) {
                for depth: Float in [4, 50, 200, 600, 1500] {
                    let screen = SIMD2(x, y)
                    let value = FroxelReference.surfaceFog(
                        screen: screen, depth: depth, uniforms: uniforms, fogs: [FroxelFog(fog)], gathered: .zero)
                    let ray =
                        uniforms.forward.xyz - uniforms.left.xyz * (x * uniforms.left.w)
                        + uniforms.up.xyz * (y * uniforms.up.w)
                    let optical = FogVolumeMaths.opticalDepth(
                        from: uniforms.origin.xyz, to: uniforms.origin.xyz + ray * depth, through: [fog])
                    #expect(abs(value.w - FogVolumeMaths.opacity(of: optical)) < 1e-6)
                    if optical > 0 {
                        fogged += 1
                        #expect(simd_length(value.xyz - fog.colour) < 1e-5)
                    } else {
                        #expect(value == .zero)
                    }
                }
            }
        }
        #expect(fogged > 50, "\(fogged) pixels behind fog")
        // Where the grid gathered plenty, its own mean colour wins.
        let gathered = SIMD4<Float>(0.6, 0.3, 0.15, 0.75)
        let deep = FroxelReference.surfaceFog(
            screen: .zero, depth: 1500, uniforms: uniforms, fogs: [FroxelFog(fog)], gathered: gathered)
        #expect(simd_length(deep.xyz - gathered.xyz / gathered.w) < 0.02)
        let middle = FroxelReference.gridCoordinates(screen: .zero, depth: FroxelGrid.far, uniforms: uniforms)
        #expect(middle == SIMD3(0.5, 0.5, (Float(FroxelGrid.depth) - 0.5) / Float(FroxelGrid.depth)))
    }

    @Test(
        "Fogged batches read the volume under validation and differ from per-pixel fog; com_parallel 0 and 1 agree",
        .tags(.gpu, .retailData),
        .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"),
        arguments: PixelFogWorldTests.maps)
    func drawsFogs(map: String) throws {
        let probe = try WorldViewProbe(map: map, width: 320, height: 240)
        let fogs = try #require(probe.scene.world?.fogs.dropFirst().prefix(3))
        let views = fogs.map(PixelFogWorldTests.view(into:))
        try PixelFogWorldTests.reload(probe, map: map, fog: .perPixel)
        let pixelFog = try views.map { try probe.draw($0, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000) }
        var changed = 0
        var volumeDraws = 0
        var fogPasses = 0
        for (number, (view, before)) in zip(views, pixelFog).enumerated() {
            // Each view is the volume's first frame, with no history, so that the two runs can be compared.
            var frames: [[UInt8]] = []
            for isParallel in [false, true] {
                probe.scene.worldSettings.isParallel = isParallel
                try PixelFogWorldTests.reload(probe, map: map, fog: .volumetric)
                frames.append(try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000))
                let draws = try #require(probe.scene.planner?.frame.draws)
                volumeDraws += draws.count { $0.key.readsVolume }
                fogPasses += draws.count { $0.key == .volumeFogPass }
                #expect(!draws.contains { $0.key == .pixelFogPass && $0.view == draws.first?.view })
            }
            #expect(frames[0] == frames[1], "\(map) view \(number): com_parallel 0 and 1 differ")
            let name = map.dropFirst(5).dropLast(4)
            try MainMenuCapture.save(frames[0], width: 320, height: 240, as: "fog-\(name)-\(number)-volume.tga")
            changed += QualityWorldTests.difference(before, frames[0]).pixels
        }
        probe.scene.worldSettings.isParallel = false
        #expect(probe.scene.pipelines.compilesVolumeFog)
        #expect(volumeDraws > 0, "\(map): no batch read the volume")
        #expect(fogPasses > 0, "\(map): no volume fog pass")
        #expect(changed > 0, "\(map): the volume changed nothing")
    }

    @Test(
        "A map without fog draws id's frames exactly under volumetric fog",
        .tags(.gpu, .retailData),
        .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
    func foglessMapUnchanged() throws {
        let probe = try WorldViewProbe(width: 320, height: 240)
        #expect(probe.scene.world?.fogs.count == 1)
        let view = WorldViewCapture.View(
            name: "spawn-3", origin: Vector3(1052, 1432, 50), angles: Vector3(5, 135, 0), pixels: [])
        let vertexFog = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
        try PixelFogWorldTests.reload(probe, map: "maps/q3dm1.bsp", fog: .volumetric)
        #expect(probe.scene.encoder.fogVolume == nil)
        #expect(try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000) == vertexFog)
        try PixelFogWorldTests.reload(probe, map: "maps/q3dm1.bsp", fog: .vertex)
    }

    @Test(
        "Under haze the sky reads the volume: its clouds get the fog pass and the picture changes",
        .tags(.gpu, .retailData),
        .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
    func skyReadsHaze() throws {
        let map = FroxelVolumeTests.map
        let probe = try WorldViewProbe(map: map, width: 320, height: 240, usesFastSky: false)
        let view = try #require(try Self.skyView(probe))
        let clear = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
        probe.scene.worldSettings.fogHaze = 2048
        try PixelFogWorldTests.reload(probe, map: map, fog: .volumetric)
        let hazy = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
        let draws = try #require(probe.scene.planner?.frame.draws)
        #expect(draws.contains { $0.key == .volumeFogPass && $0.depthRange == .sky })
        #expect(QualityWorldTests.difference(clear, hazy).pixels > 320 * 240 / 4)
        try MainMenuCapture.save(hazy, width: 320, height: 240, as: "fog-q3ctf3-haze-volume.tga")
        probe.scene.worldSettings.fogHaze = 0
    }

    /// Returns a view that sees the sky: 192 units from one of the world's larger sky faces, looking at it.
    ///
    /// The sixteen largest faces are tried, largest first, from both sides, until a drawn frame holds a sky draw.
    ///
    /// - Parameter probe: The probe, with its map loaded.
    /// - Returns: The view, or `nil` when no view sees the sky.
    /// - Throws: The renderer's error from a frame.
    static func skyView(_ probe: WorldViewProbe) throws -> WorldViewCapture.View? {
        guard let world = probe.scene.world, let materials = probe.scene.materials else { return nil }
        var faces: [(area: Float, face: WorldFace)] = []
        for surface in world.surfaces where materials[surface.material].iterator == .sky {
            guard case .face(let face) = surface.shape else { continue }
            let bounds = Bounds(containing: face.vertices.map(\.position))
            let size = bounds.maximum - bounds.minimum
            faces.append((max(size.x * size.y, size.y * size.z, size.x * size.z), face))
        }
        for (_, face) in faces.sorted(by: { $0.area > $1.area }).prefix(16) {
            let centre = face.vertices.reduce(Vector3.zero) { $0 + $1.position } / Float(face.vertices.count)
            for side: Float in [1, -1] {
                let towards = -face.plane.normal * side
                let pitch = -asin(min(max(towards.z, -1), 1)) * 180 / .pi
                let yaw = atan2(towards.y, towards.x) * 180 / .pi
                let view = WorldViewCapture.View(
                    name: "sky", origin: centre - towards * 192, angles: Vector3(max(min(pitch, 80), -80), yaw, 0),
                    pixels: [])
                _ = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
                if probe.scene.planner?.frame.draws.contains(where: { $0.depthRange == .sky }) == true { return view }
            }
        }
        return nil
    }
}
