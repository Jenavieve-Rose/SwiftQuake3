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
        guard view.width > 0, view.height > 0 else { return nil }
        viewCount += 2
        let first = frameDrawCount
        orientation = .world(viewOrigin: view.origin)
        if let world, hasWorld, settings.drawsWorld {
            addWorld(world, materials: materials, areaChanged: areaChanged)
        }
        addPolygons(scene.scenePolygons, materials: materials)
        parameters.fitFarPlane(hasWorld: hasWorld)
        speeds.farDistance = parameters.farDistance
        if settings.drawsEntities {
            try addEntities(scene.sceneEntities, world: hasWorld ? world : nil, materials: materials, models: models)
        }
        let count = min(frameDrawCount - first, Self.maximumDrawSurfaces)
        let range = sortedRange(from: first, count: count)
        try checkSorts(range, materials: materials)
        return RenderedView(
            view: view, parameters: parameters, cluster: markedCluster, lights: lights,
            entities: Array(scene.sceneEntities), draws: range)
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

    /// Checks the sorted surfaces before the first one past the portals, as `R_SortDrawSurfs` does.
    ///
    /// Portals and mirrors, which `R_MirrorViewBySurface` would draw first, come in Phase 11.
    ///
    /// - Parameters:
    ///   - range: The view's sorted surfaces.
    ///   - materials: The registry.
    /// - Throws: `EngineError.drop` when a material sorts as `SS_BAD`.
    private func checkSorts(_ range: Range<Int>, materials: MaterialRegistry) throws(EngineError) {
        for index in range {
            let key = drawSurfaces[index].key
            guard key.sortedIndex < materials.sortedHandles.count else { return }
            let material = materials[materials.sortedHandles[key.sortedIndex]]
            if material.sort > MaterialSort.portal { return }
            if material.sort == 0 { throw .drop("Shader '\(material.name)'with sort == SS_BAD") }
        }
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
