// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Game

/// A type that draws what the client and its modules ask for: the calls of id's renderer (`refexport_t`,
/// `tr_public.h`).
///
/// The client reaches its renderer only through this protocol (audit A8.3). The Metal renderer of Phase 9 conforms
/// to it, and ``RecordingRenderer`` writes each call down instead of drawing, for the tests and for headless runs.
/// Handles are numbers the renderer gives out: models, skins and shaders each have their own, and 0 means none.
///
/// ```swift
/// let configuration = renderer.beginRegistration()
/// let white = renderer.registerShader("white")
/// renderer.drawStretchPicture(x: 0, y: 0, width: 640, height: 480, textureCoordinates: SIMD4(0, 0, 1, 1),
///     shader: white)
/// ```
public protocol SceneRenderer: AnyObject {
    /// Stops the renderer, and closes its window when `destroyingWindow` is set (`Shutdown`).
    ///
    /// - Parameter destroyingWindow: Whether the window goes too.
    func shutdown(destroyingWindow: Bool)

    /// Starts registering a level's media, forgetting every handle given before, and returns the screen's
    /// configuration (`BeginRegistration`).
    ///
    /// - Returns: The configuration.
    func beginRegistration() -> RendererConfiguration

    /// Returns a model's handle, or 0 when it can't be loaded (`RegisterModel`).
    ///
    /// - Parameter name: The model's path, or `*n` for the map's nth inline model.
    /// - Returns: The handle.
    func registerModel(_ name: String) -> Int32

    /// Returns a skin's handle, or 0 when it can't be loaded (`RegisterSkin`).
    ///
    /// - Parameter name: The skin's path.
    /// - Returns: The handle.
    func registerSkin(_ name: String) -> Int32

    /// Returns a shader's handle (`RegisterShader`).
    ///
    /// - Parameters:
    ///   - name: The shader's name.
    ///   - hasMipmaps: Whether its images get smaller copies for distance; the 2D pictures of menus have none
    ///     (`RegisterShaderNoMip`).
    /// - Returns: The handle, or 0 for a name too long or empty.
    func registerShader(_ name: String, hasMipmaps: Bool) -> Int32

    /// Loads the level's map (`LoadWorld`).
    ///
    /// - Parameter name: The map's path, such as `maps/q3dm1.bsp`.
    /// - Throws: `EngineError.drop` when a map is already loaded or the file can't be read.
    func loadWorld(_ name: String) throws(EngineError)

    /// Takes the map's visibility from the collision map, which read it first (`SetWorldVisData`).
    func setWorldVisibility()

    /// Ends registering a level's media (`EndRegistration`).
    func endRegistration()

    /// Empties the scene being built (`ClearScene`).
    func clearScene()

    /// Adds an entity to the scene (`AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    func addEntity(_ entity: RenderEntity)

    /// Adds polygons that share a shader to the scene (`AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The shader's handle.
    ///   - vertexCount: The number of corners of each polygon.
    ///   - vertices: Every polygon's corners, one polygon after another.
    ///   - count: The number of polygons.
    func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32)

    /// Returns the light of the map at a point (`LightForPoint`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The light around, the light from one direction, that direction, and whether the map has a light
    ///   grid to answer from.
    func light(at point: Vector3) -> (ambient: Vector3, directed: Vector3, direction: Vector3, isFound: Bool)

    /// Adds a dynamic light to the scene (`AddLightToScene`, `AddAdditiveLightToScene`).
    ///
    /// - Parameters:
    ///   - origin: Where it is.
    ///   - intensity: Its radius, in world units.
    ///   - colour: Its red, green and blue, from 0 to 1.
    ///   - isAdditive: Whether it adds to the surfaces' light instead of modulating them.
    func addLight(at origin: Vector3, intensity: Float, colour: Vector3, isAdditive: Bool)

    /// Draws the scene built since the last ``clearScene()`` (`RenderScene`).
    ///
    /// - Parameter view: What it is seen from.
    func renderScene(_ view: RenderView)

    /// Sets the colour of the 2D pictures drawn next, or white for `nil` (`SetColor`).
    ///
    /// - Parameter colour: The red, green, blue and alpha, from 0 to 1.
    func setColour(_ colour: SIMD4<Float>?)

    /// Draws part of a shader's image stretched over a rectangle of the screen (`DrawStretchPic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in pixels.
    ///   - y: Its top.
    ///   - width: Its width.
    ///   - height: Its height.
    ///   - textureCoordinates: The part of the image: s and t of its top left, then of its bottom right.
    ///   - shader: The shader's handle; 0 is white.
    func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32)

    /// Draws a picture made by the client, such as a cinematic's frame (`DrawStretchRaw`).
    ///
    /// - Parameters:
    ///   - rectangle: Its left, top, width and height on the screen, in pixels.
    ///   - columns: The picture's width in pixels.
    ///   - rows: Its height.
    ///   - pixels: Its pixels, four bytes each.
    ///   - client: Which cinematic it is.
    ///   - isDirty: Whether it changed since the last time.
    func drawStretchRaw(
        rectangle: SIMD4<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32,
        isDirty: Bool)

    /// Loads a picture made by the client into a cinematic's image without drawing it (`UploadCinematic`).
    ///
    /// - Parameters:
    ///   - size: The width and height it is drawn at.
    ///   - columns: The picture's width in pixels.
    ///   - rows: Its height.
    ///   - pixels: Its pixels, four bytes each.
    ///   - client: Which cinematic it is.
    ///   - isDirty: Whether it changed since the last time.
    func uploadCinematic(
        size: SIMD2<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32,
        isDirty: Bool)

    /// Starts drawing a frame (`BeginFrame`).
    ///
    /// - Parameter stereoFrame: 0 for a picture for both eyes, 1 the left, 2 the right.
    func beginFrame(stereoFrame: Int32)

    /// Ends the frame and shows it (`EndFrame`).
    func endFrame()

    /// Returns the pieces of the world's surfaces a mark falls on (`MarkFragments`).
    ///
    /// - Parameters:
    ///   - points: The corners of the mark, around the point it is made at.
    ///   - projection: The direction and depth the mark is projected in.
    ///   - maximumPoints: The most points the answer may have.
    ///   - maximumFragments: The most fragments it may have.
    /// - Returns: The points of every fragment, and the fragments.
    func markFragments(points: [Vector3], projection: Vector3, maximumPoints: Int32, maximumFragments: Int32)
        -> (points: [Vector3], fragments: [MarkFragment])

    /// Returns a tag of a model between two frames (`LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame it blends from.
    ///   - endFrame: The frame it blends to.
    ///   - fraction: How far between, from 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The tag, or ``TagOrientation/none`` with `false` when the model has no such tag.
    func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> (orientation: TagOrientation, isFound: Bool)

    /// Returns the box round a model's first frame, or the box of an inline model (`ModelBounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The box; an empty one at the origin for a handle with no model.
    func bounds(ofModel model: Int32) -> Bounds

    /// Returns a font's glyphs as id's `fontInfo_t` holds them (`RegisterFont`).
    ///
    /// - Parameters:
    ///   - name: The font's name.
    ///   - pointSize: Its size.
    /// - Returns: The structure's 20,548 bytes, or `nil` when there is no such font: id's renderer then left the
    ///   module's structure as it was.
    func registerFont(named name: String, pointSize: Int32) -> [UInt8]?

    /// Makes one shader draw as another from a time on (`RemapShader`).
    ///
    /// - Parameters:
    ///   - old: The shader that changes.
    ///   - new: The shader it draws as.
    ///   - offset: The time offset, as text.
    func remapShader(_ old: String, to new: String, offset: String)

    /// Returns the next word of the map's entity text (`GetEntityToken`).
    ///
    /// - Parameter capacity: The size of the module's buffer, the word's end included.
    /// - Returns: The word, cut to fit, and `false` when there was none, after which the text starts again.
    func nextEntityToken(capacity: Int) -> (token: String, isFound: Bool)

    /// Returns `true` if one point is in the potentially visible set of another; otherwise, `false` (`inPVS`).
    ///
    /// - Parameters:
    ///   - first: The point looked from.
    ///   - second: The point looked for.
    /// - Returns: Whether the second can be seen from the first.
    func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool

    /// Returns the error that stopped a call since the last time, and forgets it.
    ///
    /// id's renderer stopped the level from inside a call (`ri.Error`). The calls here don't throw, so a renderer
    /// keeps the error and the client raises it at the end of the frame or of the registration it happened in.
    ///
    /// - Returns: The error, or `nil` when every call went through.
    func takeError() -> EngineError?
}

extension SceneRenderer {
    /// Returns `nil`: a renderer that never fails has no error to give.
    ///
    /// - Returns: `nil`.
    public func takeError() -> EngineError? { nil }
}
