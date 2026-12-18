// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
public import Quake3Game

extension ViewFrontEnd {
    /// The view flag that leaves the world out, as menus' model views do (`RDF_NOWORLDMODEL`).
    static let noWorldModel: Int32 = 1

    /// Draws a view of the current scene: finds, culls and sorts what it sees (`RE_RenderScene`, `tr_scene.c`,
    /// and `R_RenderView`, `tr_main.c`).
    ///
    /// ```swift
    /// scene.clearScene()
    /// try scene.add(entity)
    /// let rendered = try frontEnd.render(view, scene: scene, world: world, materials: materials,
    ///                                    models: models, screenHeight: 480)
    /// ```
    ///
    /// - Parameters:
    ///   - view: The client's view.
    ///   - scene: The frame's scenes; the current one is drawn.
    ///   - world: The world, or `nil` before one is loaded.
    ///   - materials: The material registry, for sort order, culling and the default material.
    ///   - models: The model handles the entities name.
    ///   - screenHeight: The screen's height in pixels, by which the viewport is turned to count from the bottom.
    /// - Returns: The view, or `nil` when its viewport is empty and nothing is drawn.
    /// - Throws: `EngineError.drop` when the view needs a world and none is loaded, an entity's kind cannot be
    ///   drawn, or a surface's material has no sort.
    public mutating func render(
        _ view: RenderView, scene: SceneLists, world: RenderWorld?, materials: MaterialRegistry,
        models: RenderModels, screenHeight: Int32
    ) throws(EngineError) -> RenderedView? {
        let hasWorld = view.flags & Self.noWorldModel == 0
        if world == nil && hasWorld { throw .drop("R_RenderScene: NULL worldmodel") }
        var areaChanged = false
        if hasWorld {
            areaChanged = areaMask != view.areaMask
            areaMask = view.areaMask
        }
        lights = settings.drawsDynamicLights && !settings.usesVertexLighting ? Array(scene.sceneLights) : []
        parameters = ViewParameters(
            origin: view.origin, axis: view.axis,
            fieldOfView: SIMD2(view.horizontalFieldOfView, view.verticalFieldOfView),
            viewport: SIMD4(view.x, screenHeight - (view.y + view.height), view.width, view.height))
        if hasWorld, settings.latchesView { parameters.widenFrustum(byDegrees: LatchedView.limit) }
        guard view.width > 0, view.height > 0 else { return nil }
        return try renderParameters(
            view, scene: scene, world: hasWorld ? world : nil, materials: materials, models: models,
            areaChanged: areaChanged)
    }

    /// Draws a view whose ``parameters`` are set: walks the world, adds the scene, sorts, and draws the view
    /// through any portal it sees first (`R_RenderView`, `tr_main.c`).
    ///
    /// - Parameters:
    ///   - view: The client's view.
    ///   - scene: The frame's scenes.
    ///   - world: The world, or `nil` for a view without one.
    ///   - materials: The registry.
    ///   - models: The models.
    ///   - areaChanged: Whether the view's area mask changed, which forces the leaves to be marked again.
    /// - Returns: The view, holding the view through its portal; with `r_portalOnly`, only the portal's view.
    /// - Throws: `EngineError.drop` when an entity's kind cannot be drawn, or a surface's material has no sort.
    mutating func renderParameters(
        _ view: RenderView, scene: SceneLists, world: RenderWorld?, materials: MaterialRegistry,
        models: RenderModels, areaChanged: Bool
    ) throws(EngineError) -> RenderedView {
        viewCount += 2
        let first = frameDrawCount
        orientation = .world(viewOrigin: parameters.origin)
        if let world, settings.drawsWorld {
            addWorld(world, materials: materials, areaChanged: areaChanged)
        }
        addPolygons(scene.scenePolygons, materials: materials)
        parameters.fitFarPlane(hasWorld: world != nil)
        speeds.farDistance = parameters.farDistance
        if settings.drawsEntities {
            try addEntities(scene.sceneEntities, world: world, materials: materials, models: models)
        }
        let count = min(frameDrawCount - first, Self.maximumDrawSurfaces)
        let range = sortedRange(from: first, count: count)
        var rendered = RenderedView(
            view: view, parameters: parameters, cluster: markedCluster, lights: lights,
            entities: settings.drawsEntities ? viewEntities : Array(scene.sceneEntities),
            entityLights: settings.drawsEntities ? entityLights : [], draws: range)
        if settings.shadows == 4 && settings.drawsEntities && !parameters.isPortal {
            rendered.modelShadows = planModelShadows()
        }
        if let portal = try portalView(
            of: rendered, scene: scene, world: world, materials: materials, models: models)
        {
            if settings.drawsPortalOnly { return portal }
            rendered.portalViews = [portal]
        }
        return rendered
    }

    /// Sorts a view's draw surfaces, and returns where they are in the ring.
    ///
    /// id sorts them where they lie, past the end of its array when the frame has wrapped; the port's ring
    /// keeps them in one piece by moving a wrapped list to the start first.
    ///
    /// - Parameters:
    ///   - first: The frame's count of draw surfaces when the view began.
    ///   - count: The number of the view's surfaces.
    /// - Returns: The range of the sorted surfaces.
    private mutating func sortedRange(from first: Int, count: Int) -> Range<Int> {
        let mask = Self.maximumDrawSurfaces - 1
        var start = first & mask
        if start + count > Self.maximumDrawSurfaces {
            let wrapped = Array(drawSurfaces[start...]) + drawSurfaces[..<(start + count - Self.maximumDrawSurfaces)]
            drawSurfaces.replaceSubrange(0..<count, with: wrapped)
            start = 0
        }
        DrawSorting.sort(&drawSurfaces, in: start..<start + count)
        return start..<start + count
    }

    /// Adds the scene's polygons, as the world's (`R_AddPolygonSurfaces`, `tr_scene.c`).
    ///
    /// - Parameters:
    ///   - polygons: The scene's polygons.
    ///   - materials: The registry.
    private mutating func addPolygons(_ polygons: ArraySlice<ScenePolygon>, materials: MaterialRegistry) {
        currentEntity = SortKey.worldEntity
        for index in polygons.indices {
            let material = material(polygons[index].material, in: materials)
            addDraw(.polygon(index), material: material, fog: polygons[index].fog, dynamicLight: 0)
        }
    }
}
