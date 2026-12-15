// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
public import Quake3Foundation
public import Quake3Game

/// The world, models, skins and the scene, answered by the stand-in until chunks 10.1 to 11.7 draw them.
extension MetalSceneRenderer {
    /// Returns a model's handle, as id's `RE_RegisterModel` numbers them.
    ///
    /// - Parameter name: The model's path, or `*n` for the map's nth inline model.
    /// - Returns: The handle, or 0 when it can't be loaded.
    public func registerModel(_ name: String) -> Int32 { stand.registerModel(name) }

    /// Returns a skin's handle (`RE_RegisterSkin`).
    ///
    /// - Parameter name: The skin file's path.
    /// - Returns: The handle, or 0.
    public func registerSkin(_ name: String) -> Int32 { stand.registerSkin(name) }

    /// Loads a map for its entities, inline models and visibility (`RE_LoadWorldMap`); drawing it is chunk 10.1.
    ///
    /// - Parameter name: The BSP file's path.
    /// - Throws: `EngineError.drop(_:)` when a world is loaded already, or the file is missing or damaged.
    public func loadWorld(_ name: String) throws(EngineError) {
        try stand.loadWorld(name)
        // COM_SkipPath, then COM_StripExtension, which cuts at the first dot.
        let file = name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? name
        worldBaseName = String(file.prefix { $0 != "." })
    }

    /// Notes the world's visibility for the next scenes (`R_SetWorldVisData`).
    public func setWorldVisibility() { stand.setWorldVisibility() }

    /// Empties the scene (`RE_ClearScene`).
    public func clearScene() { stand.clearScene() }

    /// Adds an entity to the scene (`RE_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    public func addEntity(_ entity: RenderEntity) { stand.addEntity(entity) }

    /// Adds polygons to the scene (`RE_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The material's handle.
    ///   - vertexCount: The vertices of each polygon.
    ///   - vertices: Every polygon's vertices, one after another.
    ///   - count: The polygons.
    public func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32) {
        stand.addPolygons(shader: shader, vertexCount: vertexCount, vertices: vertices, count: count)
    }

    /// Returns the light at a point of the world (`R_LightForPoint`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The ambient and directed light, the light's direction, and whether the world has a light grid.
    public func light(at point: Vector3) -> (ambient: Vector3, directed: Vector3, direction: Vector3, isFound: Bool) {
        stand.light(at: point)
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
    }

    /// Draws the scene (`RE_RenderScene`); chunks 10.6 and 11.1 draw it, until then nothing is drawn.
    ///
    /// - Parameter view: What it is seen from.
    public func renderScene(_ view: RenderView) { stand.renderScene(view) }

    /// Returns the pieces of the world's surfaces a mark falls on (`R_MarkFragments`).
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
        stand.markFragments(
            points: points, projection: projection, maximumPoints: maximumPoints, maximumFragments: maximumFragments)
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
        stand.interpolateTag(of: model, from: startFrame, to: endFrame, fraction: fraction, named: name)
    }

    /// Returns the box round a model (`R_ModelBounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The box.
    public func bounds(ofModel model: Int32) -> Bounds { stand.bounds(ofModel: model) }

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
