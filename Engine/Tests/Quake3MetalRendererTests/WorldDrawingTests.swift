// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Drawing `q3dm1` with the Metal renderer: dynamic lights, a view in part of the screen, and `r_speeds`
/// (chunks 10.5 to 10.7).
@Suite(
    "World drawing", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct WorldDrawingTests {
    /// The first deathmatch spawn point of `q3dm1`, at eye height, looking down its corridor.
    static let spawn = WorldViewCapture.View(
        name: "spawn-1", origin: Vector3(216, 1328, 50), angles: Vector3(5, 0, 0), pixels: [])

    /// Returns the view of ``spawn`` over a rectangle of the screen.
    ///
    /// - Parameters:
    ///   - rectangle: Left, top, width and height in pixels.
    ///   - time: The scene's time in milliseconds.
    /// - Returns: The view.
    static func view(over rectangle: SIMD4<Int32>, time: Int32 = 10_000) -> RenderView {
        var view = RenderView()
        view.x = rectangle.x
        view.y = rectangle.y
        view.width = rectangle.z
        view.height = rectangle.w
        view.origin = spawn.origin
        view.axis = Axis(Angles(pitch: spawn.angles.x, yaw: spawn.angles.y, roll: 0))
        view.horizontalFieldOfView = 90
        view.verticalFieldOfView = 73.739792
        view.time = time
        return view
    }

    @Test("A red dynamic light in front of the viewer makes the walls it reaches redder and nothing else")
    func dynamicLight() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let unlit = try probe.draw(Self.spawn, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
        probe.scene.beginFrame(stereoFrame: 0)
        probe.scene.clearScene()
        probe.scene.addLight(at: Vector3(320, 1328, 0), intensity: 200, colour: Vector3(1, 0, 0), isAdditive: false)
        probe.scene.renderScene(Self.view(over: SIMD4(0, 0, 640, 480)))
        probe.scene.endFrame()
        if let error = probe.scene.takeError() { throw error }
        try probe.scene.renderer.waitUntilIdle()
        let speeds = try #require(probe.scene.planner?.speeds)
        #expect(speeds.lightVertices > 0)
        #expect(speeds.lightIndexes > 0)
        let lit = probe.surface.readPixels()
        // The lit frame is blue, green, red, alpha; the unlit copy was swapped to red, green, blue, alpha.
        var brighter = 0
        for index in stride(from: 0, to: lit.count, by: 4) {
            #expect(lit[index + 2] >= unlit[index], "a red light never darkens a pixel")
            if lit[index + 2] > unlit[index] { brighter += 1 }
            #expect(lit[index + 1] == unlit[index + 1] && lit[index] == unlit[index + 2])
        }
        #expect(brighter > 10_000, "\(brighter) pixels grew redder")
    }

    @Test("A view drawn over part of the screen clears and draws only its rectangle")
    func partialViewport() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let scene = probe.scene
        let white = scene.registerShader("white", hasMipmaps: false)
        scene.beginFrame(stereoFrame: 0)
        scene.drawStretchPicture(
            x: 0, y: 0, width: 640, height: 480, textureCoordinates: SIMD4(0, 0, 1, 1), shader: white)
        scene.clearScene()
        scene.renderScene(Self.view(over: SIMD4(0, 0, 320, 240)))
        scene.endFrame()
        if let error = scene.takeError() { throw error }
        try scene.renderer.waitUntilIdle()
        let pixels = probe.surface.readPixels()
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels[(y * 640 + x) * 4..<(y * 640 + x) * 4 + 3]) }
        for (x, y) in [(330, 10), (630, 470), (10, 250), (400, 300)] {
            #expect(pixel(x, y) == [255, 255, 255], "(\(x), \(y)) is outside the view")
        }
        let inside = (0..<240).flatMap { y in (0..<320).map { x in pixel(x, y) } }
        #expect(inside.filter { $0 == [255, 255, 255] }.count < inside.count / 100)
    }

    @Test("r_speeds reports the frame before's batches and this frame's leaves, as id's counters")
    func speedsReport() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let scene = probe.scene
        scene.worldSettings.speeds = 1
        _ = try probe.draw(Self.spawn, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
        _ = scene.takeNotices()
        _ = try probe.draw(Self.spawn, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
        let report = try #require(scene.takeNotices().last?.text)
        let words = report.split(separator: " ")
        #expect(report.hasSuffix(" mtex 0.00 dc\n"), "\(report)")
        #expect(words[1] == "shaders/surfs" && words[3] == "leafs" && words[5] == "verts", "\(report)")
        let batches = words[0].split(separator: "/").compactMap { Int($0) }
        #expect(batches.count == 2 && batches[0] > 0 && batches[1] >= batches[0], "\(report)")
        #expect((Int(words[2]) ?? 0) > 0, "\(report)")
        scene.worldSettings.speeds = 3
        _ = try probe.draw(Self.spawn, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
        let cluster = try #require(scene.takeNotices().last?.text)
        #expect(cluster.hasPrefix("viewcluster: ") && cluster != "viewcluster: -1\n", "\(cluster)")
    }
}
