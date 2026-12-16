// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// T11.5: the sky, fog, a mirror, a camera portal and a rail on retail maps, and (11.6) a model's volume shadow,
/// compared with the comparison reference's renderer drawing the same.
///
/// `Reference/screen.py` loads each probe's map in the reference's client, queues the probe's entities with
/// `sq3_entity` (the portal surfaces the game would send, and a rail's core and rings) and draws the view with
/// `sq3_view`, the sky drawn (`r_fastsky 0`), as `probe-<name>.tga`; `probes.txt` holds the probes and settings.
/// The screenshots are retail art, kept in `Reference/captures` and never committed. This test draws each probe
/// with the Metal renderer and holds it to section 7.2's tolerance.
@Suite(
    "T11.5: sky, fog, mirror, portal, rail and shadow probes", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"),
    .enabled(if: ProbeCapture.load() != nil, "Needs Reference/captures/probes.txt: run Scripts/parity.sh"))
struct EffectProbeTests {
    @Test("Every probe matches the reference within the 7.2 tolerance")
    func matchesReference() throws {
        let capture = try #require(ProbeCapture.load())
        var probes: [String: WorldViewProbe] = [:]
        for probe in capture.probes {
            let renderer =
                try probes[probe.map]
                ?? WorldViewProbe(map: probe.map, width: capture.width, height: capture.height, usesFastSky: false)
            probes[probe.map] = renderer
            let entities = probe.entities.map { $0.entity(registering: renderer.scene) }
            renderer.scene.worldSettings.shadows = probe.shadows
            let drawn = try renderer.draw(
                probe.view, fieldOfView: capture.fieldOfView, time: capture.time, entities: entities)
            try MainMenuCapture.save(
                drawn, width: capture.width, height: capture.height, as: "probe-\(probe.view.name)-port.tga")
            let comparison = ScreenComparison(
                drawn: drawn, reference: probe.view.pixels, width: capture.width, excludedRows: 0..<0)
            #expect(comparison.meanAbsoluteError <= 2.0 / 255, "\(probe.view.name): \(comparison)")
            #expect(comparison.fractionWithinTolerance >= 0.99, "\(probe.view.name): \(comparison)")
        }
        #expect(capture.probes.count == 6)
    }
}

/// The probes `Reference/screen.py` wrote, read back for T11.5.
///
/// ```swift
/// guard let capture = ProbeCapture.load() else { return }
/// for probe in capture.probes { print(probe.view.name, probe.map) }
/// ```
struct ProbeCapture {
    /// One entity of a probe, as `sq3_entity` took it.
    struct Entity {
        /// The entity, its custom shader not yet registered.
        var entity: RenderEntity

        /// The custom shader's name, or a model entity's model, or `nil` for none.
        var shader: String?

        /// Returns the entity with its shader, or for a model entity its model, registered in a renderer.
        ///
        /// - Parameter scene: The renderer.
        /// - Returns: The entity.
        func entity(registering scene: MetalSceneRenderer) -> RenderEntity {
            var made = entity
            if let shader, entity.type == ViewFrontEnd.modelKind {
                made.model = scene.registerModel(shader)
            } else if let shader {
                made.customShader = scene.registerShader(shader, hasMipmaps: true)
            }
            return made
        }

        /// Reads an entity from its 27 fields, as `sq3_entity` reads them, or returns `nil` for a malformed line.
        ///
        /// - Parameter fields: The type, origin, old origin, three axes, frame, old frame, skin, shader or `-`,
        ///   colour, radius, rotation and shader time.
        init?(_ fields: [String]) {
            guard fields.count == 27 else { return nil }
            let numbers = fields.map { Float($0) ?? 0 }
            func vector(_ first: Int) -> Vector3 { Vector3(numbers[first], numbers[first + 1], numbers[first + 2]) }
            var made = RenderEntity()
            made.type = Int32(numbers[0])
            made.origin = vector(1)
            made.oldOrigin = vector(4)
            made.axis = Axis(forward: vector(7), left: vector(10), up: vector(13))
            made.frame = Int32(numbers[16])
            made.oldFrame = Int32(numbers[17])
            made.skinNumber = Int32(numbers[18])
            made.shaderColour = SIMD4((20..<24).map { UInt8(numbers[$0]) })
            made.radius = numbers[24]
            made.rotation = numbers[25]
            made.shaderTime = numbers[26]
            entity = made
            shader = fields[19] == "-" ? nil : fields[19]
        }
    }

    /// One probe: its map, its view and the reference's picture, and its entities.
    struct Probe {
        /// The map's path in the game's files.
        let map: String

        /// The viewpoint and the reference's pixels.
        let view: WorldViewCapture.View

        /// The entities queued for the view.
        var entities: [Entity]

        /// The value of `cg_shadows` for the probe, `r_shadows` in the renderer.
        var shadows = 1
    }

    /// The width of every probe in pixels.
    let width: Int

    /// The height of every probe in pixels.
    let height: Int

    /// The horizontal and vertical fields of view in degrees.
    let fieldOfView: SIMD2<Float>

    /// The scenes' time in milliseconds.
    let time: Int32

    /// The probes, in the order the reference drew them.
    let probes: [Probe]

    /// Returns the capture, or `nil` when `probes.txt` or one of its pictures is missing or doesn't agree.
    ///
    /// - Returns: The capture.
    static func load() -> ProbeCapture? {
        let folder = MainMenuCapture.folder
        guard let text = try? String(contentsOf: folder.appending(path: "probes.txt"), encoding: .utf8) else {
            return nil
        }
        var fields: [String: [String]] = [:]
        var probes: [Probe] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            guard let key = parts.first else { continue }
            if key == "probe", parts.count == 8 {
                let numbers = parts[3...].compactMap(Float.init)
                guard numbers.count == 5,
                    let file = try? Data(contentsOf: folder.appending(path: "probe-\(parts[1]).tga")),
                    let image = try? TargaImage(contents: [UInt8](file), file: "probe.tga").image
                else { return nil }
                let view = WorldViewCapture.View(
                    name: parts[1], origin: Vector3(numbers[0], numbers[1], numbers[2]),
                    angles: Vector3(numbers[3], numbers[4], 0), pixels: image.pixels)
                probes.append(Probe(map: parts[2], view: view, entities: []))
            } else if key == "entity", parts.count == 29, let entity = Entity(Array(parts[2...])),
                probes.last?.view.name == parts[1]
            {
                probes[probes.count - 1].entities.append(entity)
            } else if key == "cvar", parts.count == 4, probes.last?.view.name == parts[1] {
                guard parts[2] == "cg_shadows", let value = Int(parts[3]) else { return nil }
                probes[probes.count - 1].shadows = value
            } else {
                fields[key] = Array(parts.dropFirst())
            }
        }
        guard let width = fields["width"]?.first.flatMap({ Int($0) }),
            let height = fields["height"]?.first.flatMap({ Int($0) }),
            let fov = fields["fov"], fov.count == 2, let x = Float(fov[0]), let y = Float(fov[1]),
            let time = fields["time"]?.first.flatMap({ Int32($0) }), !probes.isEmpty,
            probes.allSatisfy({ $0.view.pixels.count == width * height * 4 })
        else { return nil }
        return ProbeCapture(width: width, height: height, fieldOfView: SIMD2(x, y), time: time, probes: probes)
    }
}
