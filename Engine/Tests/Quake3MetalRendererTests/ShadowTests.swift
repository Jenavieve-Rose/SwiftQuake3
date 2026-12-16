// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// 11.6's volume shadows with `r_shadows 2`, drawn with the depth target's stencil (doc D-18).
///
/// A player model stands on `q3dm1`'s floor, drawn under Metal validation.
@Suite(
    "Volume shadows", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct ShadowTests {
    /// Returns the frame of a viewer looking at Sarge's legs and torso on `q3dm1`, with `r_shadows` set.
    ///
    /// - Parameters:
    ///   - probe: The renderer with `q3dm1` loaded.
    ///   - shadows: The value of `r_shadows`.
    /// - Returns: The frame's pixels, red, green, blue and alpha, top row first.
    /// - Throws: Whatever drawing throws.
    static func frame(_ probe: WorldViewProbe, shadows: Int) throws -> [UInt8] {
        probe.scene.worldSettings.shadows = shadows
        var entities: [RenderEntity] = []
        for name in ["models/players/sarge/lower.md3", "models/players/sarge/upper.md3"] {
            var entity = RenderEntity()
            entity.model = probe.scene.registerModel(name)
            entity.origin = Vector3(330, 1328, 24)
            entity.oldOrigin = entity.origin
            entity.lightingOrigin = entity.origin
            entity.axis = Axis(Angles(pitch: 0, yaw: 180, roll: 0))
            entities.append(entity)
        }
        let view = WorldViewCapture.View(
            name: "shadow", origin: Vector3(216, 1328, 70), angles: Vector3(20, 0, 0), pixels: [])
        return try probe.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 10_000, entities: entities)
    }

    @Test("Shadowed pixels are 60 per cent of their unshadowed selves, and nothing else changes")
    func darkensUnderTheModel() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let lit = try Self.frame(probe, shadows: 1)
        let shadowed = try Self.frame(probe, shadows: 2)
        try MainMenuCapture.save(lit, width: 640, height: 480, as: "shadow-1-port.tga")
        try MainMenuCapture.save(shadowed, width: 640, height: 480, as: "shadow-2-port.tga")
        var darkened = 0
        var wrong = 0
        for pixel in stride(from: 0, to: lit.count, by: 4) {
            let before = (0..<3).map { Int(lit[pixel + $0]) }
            let after = (0..<3).map { Int(shadowed[pixel + $0]) }
            if before == after { continue }
            // The darkening multiplies by 153/255 and rounds; allow the blender a unit either way.
            let expected = before.map { ($0 * 153 + 127) / 255 }
            if zip(after, expected).allSatisfy({ abs($0 - $1) <= 1 }) { darkened += 1 } else { wrong += 1 }
        }
        #expect(darkened > 1_000, "darkened \(darkened)")
        #expect(wrong == 0, "changed otherwise \(wrong)")
    }
}
