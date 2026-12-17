// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Retail maps' fog drawn at each pixel (`r_fog 1`) under Metal validation, beside id's fog at each vertex
/// (`r_fog 0`): part of T14F.4.
///
/// Each view looks into one of the map's fog volumes from just above its box, at a slant, so both the fog's
/// surface and the walls that cross it are in the picture. How much changes depends on the polygons: a tall wall
/// whose top is at the fog's surface was fogged by a gradient from its top vertex to its bottom one, and is now
/// fogged as id's model says at each point, which in `q3ctf3` changes over a quarter of the frame by up to half
/// the range. The frames are written to `Reference/captures` (`fog-<map>-<n>-vertex.tga` and `-pixel.tga`) for
/// the owner's hand check.
@Suite(
    "Per-pixel fog in retail maps", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct PixelFogWorldTests {
    /// Maps with fog of each kind: lava and hell fog in pools, a slime pool, and coloured fog in a room.
    static let maps = ["maps/q3dm12.bsp", "maps/q3dm7.bsp", "maps/q3ctf3.bsp", "maps/q3tourney2.bsp"]

    /// Returns a view into a fog volume: 48 units above its box's centre, looking down at 30 degrees along x.
    ///
    /// - Parameter fog: The fog.
    /// - Returns: The view.
    static func view(into fog: WorldFog) -> WorldViewCapture.View {
        let centre = (fog.bounds.minimum + fog.bounds.maximum) / 2
        let origin = Vector3(centre.x, centre.y, fog.bounds.maximum.z + 48)
        return WorldViewCapture.View(name: "fog", origin: origin, angles: Vector3(30, 0, 0), pixels: [])
    }

    @Test("Per-pixel fog draws every map's fogs under validation; r_fog 0 again gives id's frames", arguments: maps)
    func drawsFogs(map: String) throws {
        let probe = try WorldViewProbe(map: map, width: 320, height: 240)
        let fogs = try #require(probe.scene.world?.fogs.dropFirst().prefix(3))
        #expect(!fogs.isEmpty)
        let views = fogs.map(Self.view(into:))
        let vertexFog = try views.map {
            try probe.draw($0, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
        }
        try Self.reload(probe, map: map, fog: .perPixel)
        #expect(probe.scene.pipelines.compilesPixelFog)
        var changed = 0
        for (number, (view, before)) in zip(views, vertexFog).enumerated() {
            let after = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
            let name = map.dropFirst(5).dropLast(4)
            try MainMenuCapture.save(before, width: 320, height: 240, as: "fog-\(name)-\(number)-vertex.tga")
            try MainMenuCapture.save(after, width: 320, height: 240, as: "fog-\(name)-\(number)-pixel.tga")
            let difference = QualityWorldTests.difference(before, after)
            changed += difference.pixels
        }
        #expect(changed > 0, "\(map): per-pixel fog changed nothing")
        try Self.reload(probe, map: map, fog: .vertex)
        for (view, before) in zip(views, vertexFog) {
            #expect(try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000) == before)
        }
    }

    /// Registers again with another fog mode and loads the map, as a `vid_restart` after a new `r_fog` does.
    ///
    /// - Parameters:
    ///   - probe: The probe.
    ///   - map: The map to load.
    ///   - fog: The fog mode.
    /// - Throws: The renderer's error from the registration.
    static func reload(_ probe: WorldViewProbe, map: String, fog: FogMode) throws {
        probe.scene.worldSettings.fog = fog
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld(map)
        probe.scene.endRegistration()
        if let error = probe.scene.takeError() { throw error }
    }
}
