// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that draws the native `q3_ui` module's menus and player model and plays its sounds: the renderer and
/// sound calls of `ui_syscalls.c` that `q3_ui` makes (`trap_R_*`, `trap_CM_LerpTag` and `trap_S_*`).
///
/// It is the part of ``UserInterfaceServices`` that leaves calls on the client's renderer and sound system, the
/// calls test T13.8 compares with the bytecode's. Each method does what the client does for the matching
/// `UserInterfaceImport` call of the bytecode, so both modules leave the same lines in a recording.
///
/// ```swift
/// let cursor = services.registerShaderWithoutMipmaps("menu/art/3_cursor2")
/// services.drawStretchPicture(x: 0, y: 0, width: 32, height: 32, textureCoordinates: [0, 0, 1, 1], shader: cursor)
/// ```
public protocol UserInterfaceSceneServices: AnyObject {
    // MARK: Sound

    /// Loads a sound and returns its handle (`trap_S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether it may be kept compressed.
    /// - Returns: The handle; the default sound's when it can't be read.
    /// - Throws: `EngineError` when the sound system can't take more.
    func registerSound(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32

    /// Plays a sound at the listener (`trap_S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: The listener's channel.
    /// - Throws: `EngineError` when the sound system stops the game, such as for a bad handle.
    func startLocalSound(_ sound: Int32, channel: Int32) throws(EngineError)

    // MARK: Renderer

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

    /// Loads a shader whose images get no smaller copies and returns its handle (`trap_R_RegisterShaderNoMip`).
    ///
    /// - Parameter name: The shader's name or image path.
    /// - Returns: The handle; the default shader's when it can't be read, 0 for a bad name.
    func registerShaderWithoutMipmaps(_ name: String) -> Int32

    /// Empties the scene (`trap_R_ClearScene`).
    func clearScene()

    /// Adds an entity to the scene (`trap_R_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    func addEntity(_ entity: RenderEntity)

    /// Adds a polygon to the scene (`trap_R_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - shader: The polygon's shader.
    ///   - vertices: Its corners.
    func addPolygon(shader: Int32, vertices: [PolygonVertex])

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

    /// Returns where a model's tag is between two frames (`trap_CM_LerpTag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame before.
    ///   - endFrame: The frame after.
    ///   - fraction: How far between them, from 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The tag's place, or `nil` when the model or the tag is missing; id's `R_LerpTag` then leaves it
    ///   at the origin and unturned, ``TagOrientation/none``.
    func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> TagOrientation?
}
