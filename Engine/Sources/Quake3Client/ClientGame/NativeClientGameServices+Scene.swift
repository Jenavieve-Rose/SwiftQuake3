// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking

extension NativeClientGameServices {
    // MARK: Sound

    /// Starts a sound (`trap_S_StartSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - origin: Where it plays, or `nil` to follow the entity.
    ///   - entity: The entity it belongs to.
    ///   - channel: Its channel.
    func startSound(_ sound: Int32, at origin: Vector3?, entity: Int32, channel: Int32) {
        client.sound.startSound(sound, at: origin, entity: entity, channel: channel)
    }

    /// Plays a sound without a place (`trap_S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: Its channel.
    func startLocalSound(_ sound: Int32, channel: Int32) { client.sound.startLocalSound(sound, channel: channel) }

    /// Clears the looping sounds of the last frame (`trap_S_ClearLoopingSounds`).
    ///
    /// - Parameter isKillingAll: Whether real looping sounds stop too.
    func clearLoopingSounds(killingAll isKillingAll: Bool) { client.sound.clearLoopingSounds(killingAll: isKillingAll) }

    /// Adds a looping sound for this frame (`trap_S_AddLoopingSound` and `trap_S_AddRealLoopingSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - entity: The entity it belongs to.
    ///   - origin: Where it plays.
    ///   - velocity: How fast it moves.
    ///   - isReal: Whether it keeps playing until stopped.
    func addLoopingSound(_ sound: Int32, entity: Int32, origin: Vector3, velocity: Vector3, isReal: Bool) {
        client.sound.addLoopingSound(sound, entity: entity, origin: origin, velocity: velocity, isReal: isReal)
    }

    /// Stops an entity's looping sound (`trap_S_StopLoopingSound`).
    ///
    /// - Parameter entity: The entity.
    func stopLoopingSound(entity: Int32) { client.sound.stopLoopingSound(entity: entity) }

    /// Moves an entity's sounds (`trap_S_UpdateEntityPosition`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Its position.
    func updateEntityPosition(entity: Int32, origin: Vector3) {
        client.sound.updateEntityPosition(entity: entity, origin: origin)
    }

    /// Places the listener (`trap_S_Respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The listener's entity.
    ///   - origin: The listener's position.
    ///   - axis: The listener's forward, left and up.
    ///   - isUnderwater: Whether the listener is in a liquid.
    func respatialize(entity: Int32, origin: Vector3, axis: Axis, isUnderwater: Bool) {
        client.sound.respatialize(entity: entity, origin: origin, axis: axis, isUnderwater: isUnderwater)
    }

    /// Registers a sound and prints what the sound system said about it (`trap_S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether it may be kept compressed.
    /// - Returns: The handle, or 0 for a missing sound.
    /// - Throws: `EngineError.fatal(_:)` for an empty name.
    func registerSound(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32 {
        let handle = try client.sound.register(name, isCompressed: isCompressed)
        client.print(client.sound.takeOutput())
        return handle
    }

    /// Starts the music (`trap_S_StartBackgroundTrack`).
    ///
    /// - Parameters:
    ///   - introduction: The track played first.
    ///   - loop: The track looped after it.
    func startBackgroundTrack(introduction: String, loop: String) {
        client.sound.startBackgroundTrack(introduction: introduction, loop: loop)
    }

    /// Stops the music (`trap_S_StopBackgroundTrack`).
    func stopBackgroundTrack() { client.sound.stopBackgroundTrack() }

    // MARK: Renderer

    /// Loads the map's surfaces into the renderer (`trap_R_LoadWorldMap`).
    ///
    /// - Parameter path: The map's path.
    /// - Throws: `EngineError.drop(_:)` when the map can't be read or a world is already loaded.
    func loadWorld(_ path: String) throws(EngineError) { try client.renderer.loadWorld(path) }

    /// Registers a model (`trap_R_RegisterModel`).
    ///
    /// - Parameter name: The model's path.
    /// - Returns: The handle, or 0 when it can't be found.
    func registerModel(_ name: String) -> Int32 { client.renderer.registerModel(name) }

    /// Registers a skin (`trap_R_RegisterSkin`).
    ///
    /// - Parameter name: The skin file's path.
    /// - Returns: The handle, or 0 for a bad name.
    func registerSkin(_ name: String) -> Int32 { client.renderer.registerSkin(name) }

    /// Registers a shader (`trap_R_RegisterShader` and `trap_R_RegisterShaderNoMip`).
    ///
    /// - Parameters:
    ///   - name: The shader's name or image path.
    ///   - hasMipmaps: Whether its image is mipmapped.
    /// - Returns: The handle, or 0 for a bad name.
    func registerShader(_ name: String, hasMipmaps: Bool) -> Int32 {
        client.renderer.registerShader(name, hasMipmaps: hasMipmaps)
    }

    /// Empties the scene (`trap_R_ClearScene`).
    func clearScene() { client.renderer.clearScene() }

    /// Adds an entity to the scene (`trap_R_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    func addEntity(_ entity: RenderEntity) { client.renderer.addEntity(entity) }

    /// Adds polygons to the scene (`trap_R_AddPolyToScene` and `trap_R_AddPolysToScene`).
    ///
    /// - Parameters:
    ///   - shader: The polygons' shader.
    ///   - vertexCount: The vertices of each polygon.
    ///   - vertices: Every polygon's vertices, one after another.
    ///   - count: The number of polygons.
    func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32) {
        client.renderer.addPolygons(shader: shader, vertexCount: vertexCount, vertices: vertices, count: count)
    }

    /// Adds a dynamic light to the scene (`trap_R_AddLightToScene`).
    ///
    /// - Parameters:
    ///   - origin: The light's centre.
    ///   - intensity: Its radius.
    ///   - colour: Its red, green and blue.
    func addLight(at origin: Vector3, intensity: Float, colour: Vector3) {
        client.renderer.addLight(at: origin, intensity: intensity, colour: colour, isAdditive: false)
    }

    /// Draws the scene (`trap_R_RenderScene`).
    ///
    /// - Parameter view: The view.
    func renderScene(_ view: RenderView) { client.renderer.renderScene(view) }

    /// Sets the colour of the 2D drawing that follows (`trap_R_SetColor`).
    ///
    /// - Parameter colour: The colour, or `nil` for white.
    func setColour(_ colour: SIMD4<Float>?) { client.renderer.setColour(colour) }

    /// Draws part of a shader's image over a rectangle of the screen (`trap_R_DrawStretchPic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in pixels.
    ///   - y: Its top, in pixels.
    ///   - width: Its width in pixels.
    ///   - height: Its height in pixels.
    ///   - textureCoordinates: The image's part: its left, top, right and bottom.
    ///   - shader: The shader.
    func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32
    ) {
        client.renderer.drawStretchPicture(
            x: x, y: y, width: width, height: height, textureCoordinates: textureCoordinates, shader: shader)
    }

    /// Returns a model's bounds (`trap_R_ModelBounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The bounds.
    func modelBounds(_ model: Int32) -> Bounds { client.renderer.bounds(ofModel: model) }

    /// Returns a model tag's orientation between two frames (`trap_R_LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame the blend starts from.
    ///   - endFrame: The frame the blend goes to.
    ///   - fraction: How far between the two.
    ///   - name: The tag's name.
    /// - Returns: The orientation, or `nil` when the model has no such tag.
    func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> TagOrientation? {
        let tag = client.renderer.interpolateTag(
            of: model, from: startFrame, to: endFrame, fraction: fraction, named: name)
        return tag.isFound ? tag.orientation : nil
    }

    /// Draws one shader in place of another (`trap_R_RemapShader`).
    ///
    /// - Parameters:
    ///   - old: The shader to replace.
    ///   - new: The shader drawn in its place.
    ///   - offset: The time offset, as text.
    func remapShader(_ old: String, to new: String, offset: String) {
        client.renderer.remapShader(old, to: new, offset: offset)
    }

}
