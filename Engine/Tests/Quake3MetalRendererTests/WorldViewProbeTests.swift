// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// T10.5: `q3dm1` drawn from its named viewpoints, compared with the comparison reference's renderer drawing the same.
///
/// `Reference/screen.py` loads the map in the comparison reference's client and runs `sq3_view` (`capture/sq3_screen.c`) once for
/// each viewpoint: a frame holding the world alone, the sky cleared to black (`r_fastsky 1`), with no display
/// gamma or overbright bits, read back as `view-<name>.tga`. The screenshots are retail art, kept in
/// `Reference/captures` and never committed; `views.txt` holds the viewpoints and the settings. This test draws
/// each view with the Metal renderer at the same settings and holds it to section 7.2's tolerance.
@Suite(
    "T10.5: q3dm1's named viewpoints", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"),
    .enabled(if: WorldViewCapture.load() != nil, "Needs Reference/captures/views.txt: run Scripts/parity.sh"))
struct WorldViewProbeTests {
    @Test("Every viewpoint matches the reference within the 7.2 tolerance")
    func matchesReference() throws {
        let capture = try #require(WorldViewCapture.load())
        let probe = try WorldViewProbe(width: capture.width, height: capture.height)
        for view in capture.views {
            let drawn = try probe.draw(view, fieldOfView: capture.fieldOfView, time: capture.time)
            try MainMenuCapture.save(
                drawn, width: capture.width, height: capture.height, as: "view-\(view.name)-port.tga")
            let comparison = ScreenComparison(
                drawn: drawn, reference: view.pixels, width: capture.width, excludedRows: 0..<0)
            #expect(comparison.meanAbsoluteError <= 2.0 / 255, "\(view.name): \(comparison)")
            #expect(comparison.fractionWithinTolerance >= 0.99, "\(view.name): \(comparison)")
        }
    }
}

/// The reference views of `q3dm1` that `Reference/screen.py` wrote, read back for the probe.
///
/// ```swift
/// guard let capture = WorldViewCapture.load() else { return }
/// for view in capture.views { print(view.name) }
/// ```
struct WorldViewCapture {
    /// One named viewpoint and the reference's picture from it.
    struct View {
        /// The viewpoint's name, as in `view-<name>.tga`.
        let name: String

        /// The eye's position in world units.
        let origin: Vector3

        /// The pitch, yaw and roll in degrees.
        let angles: Vector3

        /// The reference's pixels, red, green, blue and alpha, top row first.
        let pixels: [UInt8]
    }

    /// The width of every view in pixels.
    let width: Int

    /// The height of every view in pixels.
    let height: Int

    /// The horizontal and vertical fields of view in degrees.
    let fieldOfView: SIMD2<Float>

    /// The scenes' time in milliseconds.
    let time: Int32

    /// The viewpoints, in the order the reference drew them.
    let views: [View]

    /// Returns the capture, or `nil` when `views.txt` or one of its pictures is missing or doesn't agree.
    ///
    /// - Returns: The capture.
    static func load() -> WorldViewCapture? {
        let folder = MainMenuCapture.folder
        guard let text = try? String(contentsOf: folder.appending(path: "views.txt"), encoding: .utf8) else {
            return nil
        }
        var fields: [String: [String]] = [:]
        var views: [View] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            guard let key = parts.first else { continue }
            if key == "view", parts.count == 7 {
                let numbers = parts[2...].compactMap(Float.init)
                guard numbers.count == 5,
                    let file = try? Data(contentsOf: folder.appending(path: "view-\(parts[1]).tga")),
                    let image = try? TargaImage(contents: [UInt8](file), file: "view.tga").image
                else { return nil }
                views.append(
                    View(
                        name: parts[1], origin: Vector3(numbers[0], numbers[1], numbers[2]),
                        angles: Vector3(numbers[3], numbers[4], 0), pixels: image.pixels))
            } else {
                fields[key] = Array(parts.dropFirst())
            }
        }
        guard let width = fields["width"]?.first.flatMap({ Int($0) }),
            let height = fields["height"]?.first.flatMap({ Int($0) }),
            let fov = fields["fov"], fov.count == 2, let x = Float(fov[0]), let y = Float(fov[1]),
            let time = fields["time"]?.first.flatMap({ Int32($0) }), !views.isEmpty,
            views.allSatisfy({ $0.pixels.count == width * height * 4 })
        else { return nil }
        return WorldViewCapture(width: width, height: height, fieldOfView: SIMD2(x, y), time: time, views: views)
    }
}

/// The Metal renderer with a map loaded, `q3dm1` unless told otherwise, drawing one view a frame into an
/// offscreen surface.
///
/// ```swift
/// let probe = try WorldViewProbe(width: 640, height: 480)
/// let pixels = try probe.draw(view, fieldOfView: SIMD2(90, 73.74), time: 10_000)
/// ```
struct WorldViewProbe {
    /// The folder the retail archives are linked into.
    let workspace: TemporaryWorkspace

    /// The surface the frames are shown on and read from.
    let surface: OffscreenSurface

    /// The renderer.
    let scene: MetalSceneRenderer

    /// Creates the renderer at the reference's settings and loads the map.
    ///
    /// - Parameters:
    ///   - map: The map's path in the game's files.
    ///   - width: The screen's width in pixels.
    ///   - height: The screen's height in pixels.
    ///   - usesFastSky: `false` to draw the sky instead of clearing to black (`r_fastsky 0`).
    ///   - packsLightmaps: `false` to give each lightmap a texture of its own instead of an atlas cell.
    ///   - sampleCount: The samples a pixel is asked to have (`r_ext_multisample`); 1 is none, as the reference.
    ///   - anisotropy: The anisotropy of mipmapped textures (`r_ext_max_anisotropy`); 1 is none, as the reference.
    /// - Throws: Whatever setting up the GPU, the files or the map throws.
    init(
        map: String = "maps/q3dm1.bsp", width: Int, height: Int, usesFastSky: Bool = true,
        packsLightmaps: Bool = true, sampleCount: Int = 1, anisotropy: Int = 1
    ) throws {
        workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let device = try #require(GPUSupport.device)
        surface = try OffscreenSurface(device: device, size: PixelSize(width: width, height: height))
        scene = try MetalSceneRenderer(
            renderer: try MetalRenderer(device: device, surface: surface), assets: GameAssets(files: files),
            milliseconds: { 0 })
        // r_ignorehwgamma 1 in a window: no overbright bits, no display gamma.
        scene.textureSettings.overBrightBits = 0
        scene.textureSettings.deviceSupportsGamma = false
        scene.worldSettings.usesFastSky = usesFastSky
        scene.cache.packsLightmaps = packsLightmaps
        scene.requestedSampleCount = sampleCount
        scene.maximumAnisotropy = anisotropy
        _ = scene.beginRegistration()
        try scene.loadWorld(map)
        scene.endRegistration()
        if let error = scene.takeError() { throw error }
    }

    /// Draws one frame holding the world and any entities, as `sq3_view` does, and returns its pixels.
    ///
    /// When the renderer is pipelined, the frame is waited for before its pixels are read.
    ///
    /// - Parameters:
    ///   - view: The viewpoint.
    ///   - fieldOfView: The horizontal and vertical fields of view in degrees.
    ///   - time: The scene's time in milliseconds.
    ///   - entities: The entities `sq3_entity` queued for the view.
    ///   - lights: The dynamic lights added to the scene, their radius as the intensity.
    /// - Returns: The frame's pixels, red, green, blue and alpha, top row first.
    /// - Throws: An error the renderer kept from the frame.
    func draw(
        _ view: WorldViewCapture.View, fieldOfView: SIMD2<Float>, time: Int32, entities: [RenderEntity] = [],
        lights: [DynamicLight] = []
    ) throws -> [UInt8] {
        var refdef = RenderView()
        refdef.width = Int32(surface.size.width)
        refdef.height = Int32(surface.size.height)
        refdef.origin = view.origin
        refdef.axis = Axis(Angles(pitch: view.angles.x, yaw: view.angles.y, roll: view.angles.z))
        refdef.horizontalFieldOfView = fieldOfView.x
        refdef.verticalFieldOfView = fieldOfView.y
        refdef.time = time
        scene.beginFrame(stereoFrame: 0)
        scene.clearScene()
        for entity in entities { scene.addEntity(entity) }
        for light in lights {
            scene.addLight(
                at: light.origin, intensity: light.radius, colour: light.colour, isAdditive: light.isAdditive)
        }
        scene.renderScene(refdef)
        scene.endFrame()
        // Pipelined (r_smp 1), the render thread plans and draws the frame: wait for it first.
        scene.syncBackEnd()
        if let error = scene.takeError() { throw error }
        try scene.renderer.waitUntilIdle()
        let bytes = surface.readPixels()
        var pixels = bytes
        for index in stride(from: 0, to: bytes.count, by: 4) {
            pixels[index] = bytes[index + 2]
            pixels[index + 2] = bytes[index]
        }
        return pixels
    }
}
