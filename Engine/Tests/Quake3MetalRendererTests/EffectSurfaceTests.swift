// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Testing

@testable import Quake3MetalRenderer

/// The effect surfaces that id's capture can't run: beams, which id drew straight to OpenGL (chunk 11.2).
@Suite("Effect surfaces")
struct EffectSurfaceTests {
    @Test("A beam is a closed strip of six sides, 4 units out, around the world's origin as in id")
    func beamStrip() {
        var entity = RenderEntity()
        entity.type = EffectSurfaces.beam
        entity.origin = Vector3(100, 50, 0)
        entity.oldOrigin = Vector3(100, 50, 64)
        let strip = EffectSurfaces.beamStrip(of: entity)
        #expect(strip.count == 14)
        // The strip closes on the side it started with.
        #expect(strip[12] == strip[0] && strip[13] == strip[1])
        for side in stride(from: 0, to: 12, by: 2) {
            let start = strip[side]
            #expect(abs(start.z) < 1e-5)
            #expect(abs(Vector3(start.x, start.y, 0).length - 4) < 1e-4)
            #expect(strip[side + 1] - start == Vector3(0, 0, 64))
        }
    }

    @Test("A beam of no length draws nothing, and only beams are strips")
    func emptyBeam() {
        var entity = RenderEntity()
        entity.type = EffectSurfaces.beam
        #expect(EffectSurfaces.beamStrip(of: entity).isEmpty)
        let view = EffectSurfaces.View(origin: .zero, axis: Axis(forward: [1, 0, 0], left: [0, 1, 0], up: [0, 0, 1]))
        #expect(EffectSurfaces.pieces(of: entity, view: view).isEmpty)
    }
}
