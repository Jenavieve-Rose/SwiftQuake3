// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game
import simd

extension ViewFrontEnd {
    /// A surface's points as id's back end tessellated them to test a portal: positions, normals, triangles and
    /// the surface's plane (`rb_surfaceTable`, `R_PlaneForSurface`).
    struct PortalGeometry {
        /// The points, in the surface's own space.
        var points: [Vector3]

        /// The normal at each point.
        var normals: [Vector3]

        /// Three point numbers for each triangle.
        var indexes: [Int]

        /// The surface's plane; the plane of a curve is id's stand-in, facing +x through the origin.
        var plane: Plane
    }

    /// Returns the view through the first portal or mirror the view sees, or `nil` when it sees none it can draw.
    ///
    /// This is the pass of `R_SortDrawSurfs` (`tr_main.c`) over the surfaces sorted no later than portals.
    /// Each surface whose material sorts as a portal is tried in order until one draws: one is drawn at most, and
    /// a view through a portal never draws another (A11.1), so the views are at most two deep.
    ///
    /// - Parameters:
    ///   - rendered: The view, its surfaces sorted.
    ///   - scene: The frame's scenes.
    ///   - world: The world, or `nil`.
    ///   - materials: The registry.
    ///   - models: The models.
    /// - Returns: The view through the portal.
    /// - Throws: `EngineError.drop` when a material sorts as `SS_BAD`, or from drawing the portal view.
    mutating func portalView(
        of rendered: RenderedView, scene: SceneLists, world: RenderWorld?, materials: MaterialRegistry,
        models: RenderModels
    ) throws(EngineError) -> RenderedView? {
        for index in rendered.draws {
            let surface = drawSurfaces[index]
            guard surface.key.sortedIndex < materials.sortedHandles.count else { return nil }
            let material = materials[materials.sortedHandles[surface.key.sortedIndex]]
            if material.sort > MaterialSort.portal { return nil }
            if material.sort == 0 { throw .drop("Shader '\(material.name)'with sort == SS_BAD") }
            if let view = try mirrorView(
                surface, material: material, of: rendered, scene: scene, world: world, materials: materials,
                models: models)
            {
                return view
            }
        }
        return nil
    }

    /// Draws the view through one portal surface, or returns `nil` when it is off the screen, too far, recursive
    /// or without a portal entity (`R_MirrorViewBySurface`).
    ///
    /// - Parameters:
    ///   - surface: The portal surface.
    ///   - material: Its material, for the portal's range.
    ///   - rendered: The view that sees it.
    ///   - scene: The frame's scenes.
    ///   - world: The world, or `nil`.
    ///   - materials: The registry.
    ///   - models: The models.
    /// - Returns: The view through it.
    /// - Throws: `EngineError.drop` from drawing the view.
    private mutating func mirrorView(
        _ surface: DrawSurface, material: Material, of rendered: RenderedView, scene: SceneLists,
        world: RenderWorld?, materials: MaterialRegistry, models: RenderModels
    ) throws(EngineError) -> RenderedView? {
        if parameters.isPortal {
            notices.append(ConsoleNotice("WARNING: recursive mirror/portal found\n", isForDevelopers: true))
            return nil
        }
        guard settings.drawsPortals, !settings.usesFastSky, let world, case .world(let index) = surface.source,
            let geometry = Self.portalGeometry(world.surfaces[index].shape)
        else { return nil }
        let entities = rendered.entities
        let entity = entities.indices.contains(surface.key.entity) ? entities[surface.key.entity] : nil
        let match = PortalMaths.match(
            plane: geometry.plane, entity: entity, viewOrigin: parameters.origin, entities: entities)
        let isMirror = match.map { $0.entity.oldOrigin == $0.entity.origin } ?? false
        if isOffscreen(geometry, isMirror: isMirror, range: material.portalRange) { return nil }
        guard
            let portal = PortalMaths.orientations(
                plane: geometry.plane, entity: entity, viewOrigin: parameters.origin, entities: entities,
                time: rendered.view.time)
        else { return nil }
        let saved = (parameters, orientation, currentEntity, viewEntities, entityLights)
        defer { (parameters, orientation, currentEntity, viewEntities, entityLights) = saved }
        parameters = PortalMaths.view(through: portal, from: parameters)
        return try renderParameters(
            rendered.view, scene: scene, world: world, materials: materials, models: models, areaChanged: false)
    }

    /// Returns `true` if a portal surface can't be seen; otherwise, `false` (`SurfIsOffscreen`).
    ///
    /// It is off the screen when all its points are outside one side of the view's frustum, or every triangle
    /// faces away. A portal that isn't a mirror is also too far when its nearest point is past the material's
    /// range. As in id, the points are taken as world points even on an entity.
    ///
    /// - Parameters:
    ///   - geometry: The surface's points.
    ///   - isMirror: Whether the portal entity it matches makes it a mirror.
    ///   - range: The material's portal range.
    /// - Returns: Whether to skip it.
    func isOffscreen(_ geometry: PortalGeometry, isMirror: Bool, range: Float) -> Bool {
        let projection = Calibration.projectionMatrix(
            fieldOfViewX: parameters.fieldOfView.x, fieldOfViewY: parameters.fieldOfView.y,
            zNear: settings.nearDistance, zFar: parameters.farDistance)
        let clipFromWorld = projection * Calibration.viewMatrix(origin: parameters.origin, axis: parameters.axis)
        var pointAnd = ~0
        for point in geometry.points {
            let clip = clipFromWorld * SIMD4(point.x, point.y, point.z, 1)
            var flags = 0
            if clip.x >= clip.w { flags |= 1 } else if clip.x <= -clip.w { flags |= 2 }
            if clip.y >= clip.w { flags |= 4 } else if clip.y <= -clip.w { flags |= 8 }
            // Metal's depth runs from 0 at the near plane to w at the far one.
            if clip.z >= clip.w { flags |= 16 } else if clip.z <= 0 { flags |= 32 }
            pointAnd &= flags
        }
        if pointAnd != 0 { return true }
        var shortest: Float = 100_000_000
        var facing = geometry.indexes.count / 3
        for first in stride(from: 0, to: geometry.indexes.count - 2, by: 3) {
            let vertex = geometry.indexes[first]
            let toPoint = geometry.points[vertex] - parameters.origin
            shortest = min(shortest, toPoint.dot(toPoint))
            if toPoint.dot(geometry.normals[vertex]) >= 0 { facing -= 1 }
        }
        if facing == 0 { return true }
        return !isMirror && shortest > range * range
    }

    /// Returns a world surface's points for the portal test, or `nil` for a kind that is never a portal here.
    ///
    /// A face's points all take its plane's normal, as `RB_SurfaceFace` gave them. A curve is taken whole, at its
    /// finest level. Flares and skipped surfaces have none.
    ///
    /// - Parameter shape: The surface's geometry.
    /// - Returns: The points.
    static func portalGeometry(_ shape: WorldSurfaceShape) -> PortalGeometry? {
        let standIn = Plane(normal: Vector3(1, 0, 0), distance: 0)
        switch shape {
        case .face(let face):
            return PortalGeometry(
                points: face.vertices.map(\.position), normals: face.vertices.map { _ in face.plane.normal },
                indexes: face.indexes.map { Int($0) }, plane: face.plane)
        case .triangles(let triangles):
            let points = triangles.vertices.map(\.position)
            let indexes = triangles.indexes.map { Int($0) }
            guard indexes.count >= 3 else { return nil }
            // PlaneFromPoints leaves a zero normal for points in a line.
            let plane =
                Plane(through: points[indexes[0]], points[indexes[1]], points[indexes[2]])
                ?? Plane(normal: .zero, distance: 0)
            return PortalGeometry(
                points: points, normals: triangles.vertices.map(\.normal), indexes: indexes, plane: plane)
        case .grid(let grid):
            var indexes: [Int] = []
            for row in 0..<max(grid.height - 1, 0) {
                for column in 0..<max(grid.width - 1, 0) {
                    let corner = row * grid.width + column
                    indexes += [
                        corner, corner + grid.width, corner + 1, corner + 1, corner + grid.width,
                        corner + grid.width + 1,
                    ]
                }
            }
            return PortalGeometry(
                points: grid.vertices.map(\.position), normals: grid.vertices.map(\.normal), indexes: indexes,
                plane: standIn)
        case .flare, .skipped: return nil
        }
    }
}
