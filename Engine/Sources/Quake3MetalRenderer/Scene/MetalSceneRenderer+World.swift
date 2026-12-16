// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Client
import Quake3FileSystem
public import Quake3Foundation
public import Quake3Game

/// The world, models and the scene: the world, models and skins are the Metal renderer's own; the stand-in still
/// answers entity tokens and visibility, which only it reads.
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
    /// The lightmaps become textures and the map's materials are found; both go to the GPU before this returns.
    ///
    /// - Parameter name: The BSP file's path.
    /// - Throws: `EngineError.drop(_:)` when a world is loaded already, or the file is missing or damaged.
    public func loadWorld(_ name: String) throws(EngineError) {
        try stand.loadWorld(name)
        // COM_SkipPath, then COM_StripExtension, which cuts at the first dot.
        let file = name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? name
        worldBaseName = String(file.prefix { $0 != "." })
        guard var materials else { return }
        let map: BSPFile
        do {
            map = try assets.map(at: name)
        } catch {
            throw .drop("RE_LoadWorldMap: \(name): \(error)")
        }
        let loaded = try RenderWorld(map: map, name: name, materials: &materials, settings: worldSettings)
        self.materials = materials
        notices += loaded.notices
        world = loaded
        models.addBrushModels(count: loaded.submodels.count)
        planner?.models = models
        frontEnd.settings = worldSettings
        frontEnd.load(loaded)
        try sendToGPU()
    }

    /// Notes the world's visibility for the next scenes (`R_SetWorldVisData`).
    public func setWorldVisibility() { stand.setWorldVisibility() }

    /// Empties the scene (`RE_ClearScene`).
    public func clearScene() {
        stand.clearScene()
        scene.clearScene()
    }

    /// Adds an entity to the scene (`RE_AddRefEntityToScene`).
    ///
    /// A bad entity type stops the game, after the call, as id's `ERR_DROP` did.
    ///
    /// - Parameter entity: The entity.
    public func addEntity(_ entity: RenderEntity) {
        stand.addEntity(entity)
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
        stand.addPolygons(shader: shader, vertexCount: vertexCount, vertices: vertices, count: count)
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
        _ = stand.light(at: point)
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
        stand.addLight(at: origin, intensity: intensity, colour: colour, isAdditive: isAdditive)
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
        stand.renderScene(view)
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

    /// Returns the next word of the map's entity text (`R_GetEntityToken`).
    ///
    /// - Parameter capacity: The size of the module's buffer, the word's end included.
    /// - Returns: The word, and `false` when there was none.
    public func nextEntityToken(capacity: Int) -> (token: String, isFound: Bool) {
        stand.nextEntityToken(capacity: capacity)
    }

    /// Returns `true` if one point is in the potentially visible set of another; otherwise, `false` (`R_inPVS`).
    ///
    /// - Parameters:
    ///   - first: The point looked from.
    ///   - second: The point looked for.
    /// - Returns: Whether the second can be seen from the first.
    public func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool {
        stand.isInPotentiallyVisibleSet(first, second)
    }
}
