// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game

extension NativeUserInterfaceServices {
    // MARK: Sound

    /// Loads a sound and returns its handle, printing what the sound system reports (`trap_S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether it may be kept compressed.
    /// - Returns: The handle.
    /// - Throws: `EngineError` when the sound system stops the game.
    func registerSound(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32 {
        let handle = try client.sound.register(name, isCompressed: isCompressed)
        client.print(client.sound.takeOutput())
        return handle
    }

    /// Plays a sound that has no place in the world (`trap_S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: The channel it plays on.
    func startLocalSound(_ sound: Int32, channel: Int32) { client.sound.startLocalSound(sound, channel: channel) }

    // MARK: Renderer

    /// Loads a model and returns its handle, 0 when it can't be loaded (`trap_R_RegisterModel`).
    ///
    /// - Parameter name: The model's path.
    /// - Returns: The handle.
    func registerModel(_ name: String) -> Int32 { client.renderer.registerModel(name) }

    /// Loads a skin and returns its handle, 0 when it can't be loaded (`trap_R_RegisterSkin`).
    ///
    /// - Parameter name: The skin's path.
    /// - Returns: The handle.
    func registerSkin(_ name: String) -> Int32 { client.renderer.registerSkin(name) }

    /// Loads a shader whose images have no mipmaps and returns its handle (`trap_R_RegisterShaderNoMip`).
    ///
    /// - Parameter name: The shader's name.
    /// - Returns: The handle, 0 for the default shader.
    func registerShaderWithoutMipmaps(_ name: String) -> Int32 {
        client.renderer.registerShader(name, hasMipmaps: false)
    }

    /// Empties the scene (`trap_R_ClearScene`).
    func clearScene() { client.renderer.clearScene() }

    /// Adds an entity to the scene (`trap_R_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    func addEntity(_ entity: RenderEntity) { client.renderer.addEntity(entity) }

    /// Adds a polygon to the scene (`trap_R_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The polygon's shader.
    ///   - vertices: Its corners.
    func addPolygon(shader: Int32, vertices: [PolygonVertex]) {
        client.renderer.addPolygons(
            shader: shader, vertexCount: Int32(vertices.count), vertices: vertices, count: 1)
    }

    /// Adds a light to the scene (`trap_R_AddLightToScene`).
    ///
    /// - Parameters:
    ///   - origin: The light's place.
    ///   - intensity: Its radius.
    ///   - colour: Its red, green and blue, 0 to 1.
    func addLight(at origin: Vector3, intensity: Float, colour: Vector3) {
        client.renderer.addLight(at: origin, intensity: intensity, colour: colour, isAdditive: false)
    }

    /// Draws the scene from a view (`trap_R_RenderScene`).
    ///
    /// - Parameter view: The view.
    func renderScene(_ view: RenderView) { client.renderer.renderScene(view) }

    /// Sets the colour later pictures are drawn in, or white for `nil` (`trap_R_SetColor`).
    ///
    /// - Parameter colour: The red, green, blue and alpha, 0 to 1.
    func setColour(_ colour: SIMD4<Float>?) { client.renderer.setColour(colour) }

    /// Draws part of a shader's image stretched over a rectangle of the screen (`trap_R_DrawStretchPic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in screen pixels.
    ///   - y: Its top.
    ///   - width: Its width.
    ///   - height: Its height.
    ///   - textureCoordinates: The image's part: left, top, right and bottom texture coordinates.
    ///   - shader: The shader.
    func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32
    ) {
        client.renderer.drawStretchPicture(
            x: x, y: y, width: width, height: height, textureCoordinates: textureCoordinates, shader: shader)
    }

    /// Returns where a model's tag is between two frames, or `nil` when the model has no such tag
    /// (`trap_CM_LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model.
    ///   - startFrame: The frame it moves from.
    ///   - endFrame: The frame it moves to.
    ///   - fraction: How far it is between them, 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The tag's place in the model's frame.
    func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> TagOrientation? {
        let tag = client.renderer.interpolateTag(
            of: model, from: startFrame, to: endFrame, fraction: fraction, named: name)
        return tag.isFound ? tag.orientation : nil
    }
}
