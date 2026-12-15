// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that plays the native `cgame` module's sounds and draws its scene and screen: the sound and renderer
/// calls of `cg_syscalls.c` (`trap_S_*` and `trap_R_*`).
///
/// It is the part of ``ClientGameServices`` that leaves calls on the client's renderer and sound system, the calls
/// the demo tests compare with the bytecode's (T8.7). Each method does what the client does for the matching
/// bytecode call.
///
/// ```swift
/// let sound = try services.registerSound("sound/player/talk.wav", isCompressed: false)
/// services.startLocalSound(sound, channel: 6)  // CHAN_LOCAL_SOUND
/// ```
public protocol ClientGameSceneServices: AnyObject {
    // MARK: Sound

    /// Plays a sound once (`trap_S_StartSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - origin: Where it plays, or `nil` to follow the entity.
    ///   - entity: The entity that makes it.
    ///   - channel: The entity's channel, which a later sound on it cuts off.
    func startSound(_ sound: Int32, at origin: Vector3?, entity: Int32, channel: Int32)

    /// Plays a sound at the listener (`trap_S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: The listener's channel.
    func startLocalSound(_ sound: Int32, channel: Int32)

    /// Stops the looping sounds (`trap_S_ClearLoopingSounds`).
    ///
    /// - Parameter isKillingAll: Whether to stop them at once rather than let this frame's be added again.
    func clearLoopingSounds(killingAll isKillingAll: Bool)

    /// Keeps a sound playing on an entity this frame (`trap_S_AddLoopingSound` and
    /// `trap_S_AddRealLoopingSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - entity: The entity.
    ///   - origin: Where it plays.
    ///   - velocity: How fast the entity moves, in units a second.
    ///   - isReal: Whether it is heard only from nearby rather than at a fixed loudness.
    func addLoopingSound(_ sound: Int32, entity: Int32, origin: Vector3, velocity: Vector3, isReal: Bool)

    /// Stops an entity's looping sound (`trap_S_StopLoopingSound`).
    ///
    /// - Parameter entity: The entity.
    func stopLoopingSound(entity: Int32)

    /// Moves the sounds an entity makes (`trap_S_UpdateEntityPosition`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Its new place.
    func updateEntityPosition(entity: Int32, origin: Vector3)

    /// Places the listener (`trap_S_Respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The listener's entity, whose own sounds are heard at full loudness.
    ///   - origin: The listener's place.
    ///   - axis: The listener's orientation.
    ///   - isUnderwater: Whether the listener is under water.
    func respatialize(entity: Int32, origin: Vector3, axis: Axis, isUnderwater: Bool)

    /// Loads a sound and returns its handle (`trap_S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether it may be kept compressed.
    /// - Returns: The handle; the default sound's when it can't be read.
    /// - Throws: `EngineError` when the sound system can't take more.
    func registerSound(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32

    /// Plays music (`trap_S_StartBackgroundTrack`).
    ///
    /// - Parameters:
    ///   - introduction: The file played first.
    ///   - loop: The file played after it, over and over.
    func startBackgroundTrack(introduction: String, loop: String)

    /// Stops the music (`trap_S_StopBackgroundTrack`).
    func stopBackgroundTrack()

    // MARK: Renderer

    /// Loads the map's surfaces for drawing (`trap_R_LoadWorldMap`).
    ///
    /// - Parameter path: The map's path.
    /// - Throws: `EngineError` when the map can't be read.
    func loadWorld(_ path: String) throws(EngineError)

    /// Loads a model and returns its handle, or 0 (`trap_R_RegisterModel`).
    ///
    /// - Parameter name: The model's path.
    /// - Returns: The handle.
    func registerModel(_ name: String) -> Int32

    /// Loads a skin and returns its handle, or 0 (`trap_R_RegisterSkin`).
    ///
    /// - Parameter name: The skin's path.
    /// - Returns: The handle.
    func registerSkin(_ name: String) -> Int32

    /// Loads a shader and returns its handle; the default shader's when it can't (`trap_R_RegisterShader` and
    /// `trap_R_RegisterShaderNoMip`).
    ///
    /// - Parameters:
    ///   - name: The shader's name.
    ///   - hasMipmaps: Whether its images get smaller copies for distance, as world textures do.
    /// - Returns: The handle.
    func registerShader(_ name: String, hasMipmaps: Bool) -> Int32

    /// Empties the scene (`trap_R_ClearScene`).
    func clearScene()

    /// Adds an entity to the scene (`trap_R_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    func addEntity(_ entity: RenderEntity)

    /// Adds polygons to the scene (`trap_R_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The polygons' shader.
    ///   - vertexCount: The corners of each polygon.
    ///   - vertices: The corners of all of them.
    ///   - count: The number of polygons.
    func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32)

    /// Adds a light to the scene (`trap_R_AddLightToScene`).
    ///
    /// - Parameters:
    ///   - origin: The light's place.
    ///   - intensity: Its radius.
    ///   - colour: Its red, green and blue, from 0 to 1.
    func addLight(at origin: Vector3, intensity: Float, colour: Vector3)

    /// Draws the scene (`trap_R_RenderScene`).
    ///
    /// - Parameter view: The view.
    func renderScene(_ view: RenderView)

    /// Sets the colour of the pictures drawn next, or white (`trap_R_SetColor`).
    ///
    /// - Parameter colour: The red, green, blue and alpha, from 0 to 1, or `nil` for white.
    func setColour(_ colour: SIMD4<Float>?)

    /// Draws part of a shader's image over a rectangle of the screen (`trap_R_DrawStretchPic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in pixels.
    ///   - y: The rectangle's top, in pixels.
    ///   - width: Its width in pixels.
    ///   - height: Its height in pixels.
    ///   - textureCoordinates: The image's part: its left, top, right and bottom, from 0 to 1.
    ///   - shader: The shader.
    func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32)

    /// Returns a model's bounds (`trap_R_ModelBounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The bounds; empty for a model that isn't loaded.
    func modelBounds(_ model: Int32) -> Bounds

    /// Returns where a model's tag is between two frames, or `nil` when it has none (`trap_R_LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame before.
    ///   - endFrame: The frame after.
    ///   - fraction: How far between them, from 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The tag's place, or `nil` when the model or the tag is missing, where id gives the identity.
    func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> TagOrientation?

    /// Draws one shader in place of another (`trap_R_RemapShader`).
    ///
    /// - Parameters:
    ///   - old: The shader to replace.
    ///   - new: The shader drawn instead.
    ///   - offset: The time offset of the new shader, as text.
    func remapShader(_ old: String, to new: String, offset: String)

}
