// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Client
import Quake3FileSystem
public import Quake3Foundation
public import Quake3Game

/// The world, models and the scene: the map, its entity text and visibility, models, skins and the scene's lists.
extension MetalSceneRenderer {
    /// Returns a model's handle, reading it the first time (`RE_RegisterModel`, `tr_model.c`).
    ///
    /// The model's materials are found as it loads, and their images and pipelines go to the GPU before this
    /// returns.
    ///
    /// - Parameter name: The model's path, or `*n` for the map's nth inline model.
    /// - Returns: The handle, or 0 when it can't be loaded or the renderer isn't registered.
    public func registerModel(_ name: String) -> Int32 {
        guard isRegistered, var materials else { return 0 }
        let files = assets.files
        do {
            let handle = try models.register(
                name, loading: { path throws(MalformedDataError) in try files.contents(of: path) },
                materials: &materials, notices: &notices)
            self.materials = materials
            syncBackEnd()
            planner?.models = models
            try sendToGPU()
            return handle
        } catch {
            self.materials = materials
            pendingError = error
            return 0
        }
    }

    /// Returns a skin's handle, reading it the first time (`RE_RegisterSkin`, `tr_image.c`).
    ///
    /// - Parameter name: The skin file's path, or a material's name.
    /// - Returns: The handle, or 0.
    public func registerSkin(_ name: String) -> Int32 {
        guard isRegistered, var materials else { return 0 }
        let files = assets.files
        do {
            let handle = try models.skins.register(
                name, loading: { path throws(MalformedDataError) in try files.contents(of: path) },
                materials: &materials, notices: &notices)
            self.materials = materials
            syncBackEnd()
            planner?.models = models
            try sendToGPU()
            return handle
        } catch {
            self.materials = materials
            pendingError = error
            return 0
        }
    }

    /// Loads a map: its entities, inline models and visibility, and everything that draws it (`RE_LoadWorldMap`).
    ///
    /// The entity text is kept for ``nextEntityToken(capacity:)`` even before a registration. The lightmaps become
    /// textures and the map's materials are found; both go to the GPU before this returns.
    ///
    /// - Parameter name: The BSP file's path.
    /// - Throws: `EngineError.drop(_:)` when a world is loaded already, or the file is missing or damaged.
    public func loadWorld(_ name: String) throws(EngineError) {
        guard entityText == nil else { throw .drop("ERROR: attempted to redundantly load world map\n") }
        let map: BSPFile
        do {
            guard let contents = try assets.files.contents(of: name) else {
                throw EngineError.drop("RE_LoadWorldMap: \(name) not found")
            }
            map = try BSPFile(contents: contents, file: name)
        } catch let error as EngineError {
            throw error
        } catch {
            throw .drop("RE_LoadWorldMap: \(name): \(error)")
        }
        let text = ScriptTokenizer(bytes: map.entityText)
        entityText = text
        entityCursor = text
        // COM_SkipPath, then COM_StripExtension, which cuts at the first dot.
        let file = name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? name
        worldBaseName = String(file.prefix { $0 != "." })
        guard var materials else { return }
        let loaded = try RenderWorld(map: map, name: name, materials: &materials, settings: worldSettings)
        self.materials = materials
        notices += loaded.notices
        world = loaded
        models.addBrushModels(count: loaded.submodels.count)
        syncBackEnd()
        planner?.models = models
        frontEnd.settings = worldSettings
        frontEnd.load(loaded)
        try sendToGPU()
        try prepareVolumetricFog(of: loaded)
        try prepareModelShadows(of: loaded)
    }

    /// Notes the world's visibility for the next scenes (`R_SetWorldVisData`).
    public func setWorldVisibility() {}

    /// Empties the scene (`RE_ClearScene`).
    public func clearScene() {
        scene.clearScene()
    }

    /// Adds an entity to the scene (`RE_AddRefEntityToScene`).
    ///
    /// A bad entity type stops the game, after the call, as id's `ERR_DROP` did.
    ///
    /// - Parameter entity: The entity.
    public func addEntity(_ entity: RenderEntity) {
        guard isRegistered else { return }
        do {
            try scene.add(entity)
        } catch {
            pendingError = error
        }
    }

    /// Adds polygons to the scene (`RE_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The material's handle.
    ///   - vertexCount: The vertices of each polygon.
    ///   - vertices: Every polygon's vertices, one after another.
    ///   - count: The polygons.
    public func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32) {
        guard isRegistered else { return }
        let used = Array(vertices.prefix(Int(max(vertexCount, 0)) * Int(max(count, 0))))
        notices += scene.addPolygons(
            material: shader, vertexCount: Int(vertexCount), vertices: used, fogs: world?.fogs ?? [])
    }

    /// Returns the light at a point of the world (`R_LightForPoint`, `tr_light.c`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The ambient and directed light, the light's direction, and whether the world has a light grid.
    public func light(at point: Vector3) -> (ambient: Vector3, directed: Vector3, direction: Vector3, isFound: Bool) {
        guard let grid = world?.lightGrid else { return (.zero, .zero, .zero, false) }
        let light = EntityLighting.sample(
            grid, at: point, ambientScale: worldSettings.ambientScale, directedScale: worldSettings.directedScale)
        return (light.ambient, light.directed, light.direction, true)
    }

    /// Adds a dynamic light to the scene (`RE_AddLightToScene`, `RE_AddAdditiveLightToScene`).
    ///
    /// - Parameters:
    ///   - origin: The light's centre.
    ///   - intensity: Its radius.
    ///   - colour: Its red, green and blue.
    ///   - isAdditive: Whether it adds without the usual scaling.
    public func addLight(at origin: Vector3, intensity: Float, colour: Vector3, isAdditive: Bool) {
        guard isRegistered else { return }
        scene.add(DynamicLight(origin: origin, radius: intensity, colour: colour, isAdditive: isAdditive))
    }

    /// Draws the scene (`RE_RenderScene`): the front end sorts what the view sees, and the frame's commands
    /// gain the view for the back end.
    ///
    /// A scene without a world that asks for one stops the game after the call, as id's `ERR_DROP` did.
    ///
    /// - Parameter view: What it is seen from.
    public func renderScene(_ view: RenderView) {
        guard isRegistered, let materials else { return }
        defer { scene.clearScene() }
        // The front end reads its cvars at each view, as id's does.
        frontEnd.settings = worldSettings
        do {
            let rendered = try frontEnd.render(
                view, scene: scene, world: world, materials: materials, models: models,
                screenHeight: Int32(renderer.targets.size.height))
            notices += frontEnd.takeNotices()
            if let rendered { commands.add(.drawSurfaces(rendered)) }
        } catch {
            notices += frontEnd.takeNotices()
            pendingError = error
        }
    }

    /// Returns the pieces of the world's surfaces a mark falls on (`R_MarkFragments`).
    ///
    /// Without a world there are none. See ``MarkProjector``.
    ///
    /// - Parameters:
    ///   - points: The mark's corners.
    ///   - projection: The direction and depth it is projected in.
    ///   - maximumPoints: The most points the answer may have.
    ///   - maximumFragments: The most fragments it may have.
    /// - Returns: The points of every fragment, and the fragments.
    public func markFragments(
        points: [Vector3], projection: Vector3, maximumPoints: Int32, maximumFragments: Int32
    ) -> (points: [Vector3], fragments: [MarkFragment]) {
        guard let world, let materials else { return ([], []) }
        var projector = MarkProjector(world: world, materials: materials)
        return projector.fragments(
            of: points, projection: projection, maximumPoints: Int(maximumPoints),
            maximumFragments: Int(maximumFragments))
    }

    /// Returns a tag of a model between two frames (`R_LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame it blends from.
    ///   - endFrame: The frame it blends to.
    ///   - fraction: How far between, from 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The tag, and whether the model has it.
    public func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> (orientation: TagOrientation, isFound: Bool) {
        var orientation = TagOrientation.none
        guard let mesh = models.mesh(model) else { return (orientation, false) }
        let tag = mesh.interpolatedTag(name, from: Int(startFrame), to: Int(endFrame), fraction: fraction)
        orientation.origin = tag.origin
        orientation.axis = tag.axis
        return (orientation, tag.isFound)
    }

    /// Returns the box round a model: a brush model's, or the first frame of a mesh's finest level; zeros for a
    /// bad handle (`R_ModelBounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The box.
    public func bounds(ofModel model: Int32) -> Bounds {
        switch models[model] {
        case .brush(let index): world?.submodels[index].bounds ?? Bounds(minimum: .zero, maximum: .zero)
        case .mesh(let index): models.meshes[index].finest.frames[0].bounds
        case .bad: Bounds(minimum: .zero, maximum: .zero)
        }
    }

    /// Returns the next word of the map's entity text, starting over after the last (`R_GetEntityToken`).
    ///
    /// - Parameter capacity: The size of the module's buffer, the word's end included; the word is cut to fit.
    /// - Returns: The word, and `false` once the text is exhausted.
    public func nextEntityToken(capacity: Int) -> (token: String, isFound: Bool) {
        let word = entityCursor.next() ?? ""
        let token = String(gameBytes: word.gameBytes.prefix(max(capacity - 1, 0)))
        guard entityCursor.isAtEnd || word.isEmpty else { return (token, true) }
        entityCursor = entityText ?? ScriptTokenizer(bytes: [])
        return (token, false)
    }

    /// Returns `true` if one point is in the potentially visible set of another; otherwise, `false` (`R_inPVS`).
    ///
    /// id found each point's leaf with `R_PointInLeaf` and read the first's row with `CM_ClusterPVS`, which gives
    /// the first row for a cluster outside the map. A second point outside the map is never visible, where id read
    /// before the row; a map without visibility sees everything.
    ///
    /// - Parameters:
    ///   - first: The point looked from.
    ///   - second: The point looked for.
    /// - Returns: Whether the second can be seen from the first; `false` with no world loaded.
    public func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool {
        guard let world else { return false }
        let viewer = world.nodes[world.leaf(containing: first)].cluster
        let cluster = world.nodes[world.leaf(containing: second)].cluster
        guard (0..<world.clusterCount).contains(cluster) else { return false }
        guard let visibility = world.visibility else { return true }
        let row = (0..<world.clusterCount).contains(viewer) ? viewer : 0
        return visibility[row * world.clusterBytes + (cluster >> 3)] & (1 << (cluster & 7)) != 0
    }
}
