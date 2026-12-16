// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Portals and mirrors in the front end (11.5): one view through the first portal a view sees, never one inside
/// another (A11.1), and the cvars that turn them off or show them alone.
@Suite(
    "Portals and mirrors", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct PortalTests {
    /// The mirror portal entity of `q3dm0`, as the game sends it: its old origin is its origin.
    static var mirror: RenderEntity {
        var entity = RenderEntity()
        entity.type = ViewFrontEnd.portalKind
        entity.origin = Vector3(-1152, -1316, 56)
        entity.oldOrigin = entity.origin
        return entity
    }

    /// Returns the front end's view of the mirror in `q3dm0`.
    ///
    /// - Parameters:
    ///   - probe: The renderer with `q3dm0` loaded.
    ///   - settings: Changes to the front end's settings.
    /// - Returns: The view the front end returned.
    /// - Throws: Whatever the front end throws.
    static func mirrorView(
        _ probe: WorldViewProbe, settings: (inout WorldSettings) -> Void = { _ in }
    ) throws -> RenderedView? {
        let scene = probe.scene
        var view = RenderView()
        view.width = 640
        view.height = 480
        view.origin = Vector3(-1154, -1180, 60)
        view.axis = Axis(Angles(pitch: 0, yaw: 270, roll: 0))
        view.horizontalFieldOfView = 90
        view.verticalFieldOfView = 73.739792
        view.time = 10_000
        var lists = SceneLists()
        try lists.add(Self.mirror)
        scene.frontEnd.settings = scene.worldSettings
        settings(&scene.frontEnd.settings)
        scene.frontEnd.beginFrame()
        return try scene.frontEnd.render(
            view, scene: lists, world: scene.world, materials: try #require(scene.materials),
            models: scene.models, screenHeight: 480)
    }

    @Test("A view of the mirror draws one reflected view first, which draws none of its own")
    func mirrorDrawsOneView() throws {
        let probe = try WorldViewProbe(map: "maps/q3dm0.bsp", width: 640, height: 480, usesFastSky: false)
        let rendered = try #require(try Self.mirrorView(probe))
        #expect(rendered.portalViews.count == 1)
        let reflected = try #require(rendered.portalViews.first)
        #expect(reflected.parameters.isPortal && reflected.parameters.isMirror)
        #expect(reflected.portalViews.isEmpty)
        // The viewer is reflected in the mirror's plane, which faces +y at y = -1341.
        #expect(abs(reflected.parameters.origin.y - (-1341 - 161)) < 1)
        #expect(reflected.parameters.axis.forward.y > 0.99)
        let plane = try #require(reflected.parameters.portalPlane)
        // It keeps what lies in front of the mirror, the room the viewer is in.
        #expect(abs(plane.normal.y - 1) < 1e-4 && abs(plane.distance + 1341) < 1)
    }

    @Test("A portal view that sees a portal refuses to draw another, with a developer warning (A11.1)")
    func recursionIsRefused() throws {
        let probe = try WorldViewProbe(map: "maps/q3dm0.bsp", width: 640, height: 480, usesFastSky: false)
        let scene = probe.scene
        _ = try Self.mirrorView(probe)
        _ = scene.frontEnd.takeNotices()
        // The main view again, but as if it were itself seen through a portal.
        scene.frontEnd.parameters.isPortal = true
        var lists = SceneLists()
        try lists.add(Self.mirror)
        let nested = try scene.frontEnd.renderParameters(
            RenderView(), scene: lists, world: scene.world, materials: try #require(scene.materials),
            models: scene.models, areaChanged: false)
        #expect(nested.portalViews.isEmpty)
        let notices = scene.frontEnd.takeNotices()
        #expect(notices.contains { $0.text == "WARNING: recursive mirror/portal found\n" && $0.isForDevelopers })
    }

    @Test("r_noportals and r_fastsky draw no portal view; r_portalOnly draws only the portal's")
    func settingsAreFollowed() throws {
        let probe = try WorldViewProbe(map: "maps/q3dm0.bsp", width: 640, height: 480, usesFastSky: false)
        #expect(try Self.mirrorView(probe) { $0.drawsPortals = false }?.portalViews.isEmpty == true)
        #expect(try Self.mirrorView(probe) { $0.usesFastSky = true }?.portalViews.isEmpty == true)
        let only = try #require(try Self.mirrorView(probe) { $0.drawsPortalOnly = true })
        #expect(only.parameters.isMirror && only.portalViews.isEmpty)
    }

    @Test("Without a portal entity near its plane, a portal surface draws nothing through it")
    func needsAnEntity() throws {
        let plane = Plane(normal: Vector3(0, 1, 0), distance: -1341)
        #expect(
            PortalMaths.orientations(
                plane: plane, entity: nil, viewOrigin: .zero, entities: [Self.mirror], time: 0) != nil)
        var far = Self.mirror
        far.origin.y += 100
        #expect(
            PortalMaths.orientations(plane: plane, entity: nil, viewOrigin: .zero, entities: [far], time: 0) == nil)
    }
}
