// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
import Quake3Collision
public import Quake3FileSystem
public import Quake3Foundation
public import Quake3Game

/// A renderer that draws nothing and writes every call down, for tests and headless clients (design doc 8.7).
///
/// It answers as id's renderer would where the client and its modules can tell, by the rules that the comparison
/// harness's recording renderer (`Reference/id/client_renderer.c`) also follows, so that both record the same calls:
///
/// - Models, skins and shaders each have their own handles, from 1 in the order of first registration, and start
///   again at every ``beginRegistration()``, as `R_Init` makes them. A name asked again gets its handle again.
/// - A model is found as `RE_RegisterModel` finds one: the file and its two lower levels of detail, each with the
///   MD3 identifier. One that isn't keeps its handle and answers 0. Bounds and tags come from the file (level 0),
///   as `R_ModelBounds` and `R_LerpTag` give them. ``loadWorld(_:)`` registers the inline models, `*0` on.
/// - A skin is `RE_RegisterSkin`'s: 0 for an empty name, a missing file or one with no surfaces; another name than
///   a `.skin` file is a skin of one shader.
/// - A shader is never missing; names are compared case aside and without their extension, as `R_FindShader` does.
/// - ``isInPotentiallyVisibleSet(_:_:)`` asks the map's clusters. ``markFragments(points:projection:maximumPoints:maximumFragments:)``
///   finds none until the port has `tr_marks.c` (chunk 11.6, deferred-test ledger L-4).
///
/// ```swift
/// let recording = CallRecording()
/// let renderer = RecordingRenderer(files: files, recording: recording)
/// _ = renderer.beginRegistration()
/// renderer.registerModel("models/powerups/health/large_cross.md3")  // 1
/// ```
public final class RecordingRenderer: SceneRenderer {
    /// A model the renderer registered.
    struct Model {
        /// The name it was registered by, compared in its exact case.
        let name: String

        /// Whether it was found; a model that wasn't answers 0.
        let isFound: Bool

        /// Its level-0 file, or `nil`.
        let file: MD3Model?

        /// An inline model's box, or `nil` for another model.
        let inlineBounds: Bounds?
    }

    /// The game's files.
    let files: GameFileSystem

    /// Where the calls are written.
    let recording: CallRecording

    /// The models, in handle order: handle n is element n − 1.
    var models: [Model] = []

    /// The skins' names and whether each was found, in handle order.
    var skins: [(name: String, isFound: Bool)] = []

    /// The shaders' names without their extensions, in handle order.
    var shaders: [String] = []

    /// The map's entity text from its start, or `nil` before a map is loaded.
    var entityText: ScriptTokenizer?

    /// The entity text from the next word on.
    var entityCursor = ScriptTokenizer(bytes: [])

    /// The map's collision tree, for its clusters, or `nil` before a map is loaded.
    var world: CollisionMap?

    /// Creates a renderer with nothing registered.
    ///
    /// - Parameters:
    ///   - files: The game's files, which models and skins are read from.
    ///   - recording: Where the calls are written.
    public init(files: GameFileSystem, recording: CallRecording) {
        self.files = files
        self.recording = recording
    }

    /// Records a shutdown (`shutdown`).
    ///
    /// - Parameter destroyingWindow: Whether the window would be closed too; written as 1 or 0.
    public func shutdown(destroyingWindow: Bool) { recording.record("shutdown\t\(destroyingWindow ? 1 : 0)") }

    /// Forgets every model, skin, shader and the world, records the call, and returns a fixed 640 × 480 configuration
    /// (`beginregistration`).
    ///
    /// - Returns: The configuration the client and modules read as `glconfig`.
    public func beginRegistration() -> RendererConfiguration {
        models = []
        skins = []
        shaders = []
        entityText = nil
        world = nil
        var configuration = RendererConfiguration()
        configuration.rendererName = "SwiftQuake3 recording renderer"
        configuration.maximumTextureSize = 2048
        configuration.maximumActiveTextures = 2
        configuration.colourBits = 32
        configuration.depthBits = 24
        configuration.stencilBits = 8
        configuration.width = 640
        configuration.height = 480
        configuration.windowAspect = Float(640) / 480
        configuration.displayFrequency = 60
        configuration.isFullscreen = 1
        recording.record("beginregistration")
        return configuration
    }

    /// Records a shader's registration and returns its handle, the same for the same name (`registershader` or
    /// `registershadernomip`).
    ///
    /// Names are compared without case and up to their first dot, as `RE_RegisterShader` strips the extension. An
    /// empty name or one of `MAX_QPATH` bytes or more records 0.
    ///
    /// - Parameters:
    ///   - name: The shader's name or image path.
    ///   - hasMipmaps: Whether the image would be mipmapped; it picks the label only.
    /// - Returns: The handle, from 1, or 0 for a bad name.
    public func registerShader(_ name: String, hasMipmaps: Bool) -> Int32 {
        let label = hasMipmaps ? "registershader" : "registershadernomip"
        let bytes = name.gameBytes
        guard !bytes.isEmpty, bytes.count < GamePath.maximumLength else {
            recording.record("\(label)\t\(name)\t0")
            return 0
        }
        // COM_StripExtension cuts at the first dot.
        let stripped = String(gameBytes: bytes.prefix { $0 != UInt8(ascii: ".") })
        let index = shaders.firstIndex { $0.matchesIgnoringCase(stripped) } ?? shaders.count
        if index == shaders.count { shaders.append(stripped) }
        recording.record("\(label)\t\(name)\t\(index + 1)")
        return Int32(index + 1)
    }

    /// Records the map's load and reads its inline models' bounds, entity text and visibility (`loadworld`).
    ///
    /// - Parameter name: The BSP file's path.
    /// - Throws: `EngineError.drop(_:)` when a world is already loaded, or the file is missing or damaged.
    public func loadWorld(_ name: String) throws(EngineError) {
        recording.record("loadworld\t\(name)")
        guard entityText == nil else { throw .drop("ERROR: attempted to redundantly load world map\n") }
        let file: BSPFile
        do {
            guard let contents = try files.contents(of: name) else {
                throw EngineError.drop("RE_LoadWorldMap: \(name) not found")
            }
            file = try BSPFile(contents: contents, file: name)
            world = try CollisionMap(file)
        } catch let error as EngineError {
            throw error
        } catch {
            throw .drop("RE_LoadWorldMap: \(name): \(error)")
        }
        for (index, model) in file.models.enumerated() {
            models.append(Model(name: "*\(index)", isFound: true, file: nil, inlineBounds: model.bounds))
        }
        let text = ScriptTokenizer(bytes: file.entityText)
        entityText = text
        entityCursor = text
    }

    /// Records the world's visibility being handed over (`setworldvisdata`).
    public func setWorldVisibility() { recording.record("setworldvisdata") }

    /// Records the end of registration (`endregistration`).
    public func endRegistration() { recording.record("endregistration") }

    /// Records the scene being emptied (`clearscene`).
    public func clearScene() { recording.record("clearscene") }

    /// Records an entity added to the scene, as the hexadecimal words of its `refEntity_t` (`addrefentity`).
    ///
    /// - Parameter entity: The entity.
    public func addEntity(_ entity: RenderEntity) {
        var writer = WordWriter()
        writer.append(raw: entity.words)
        recording.record("addrefentity" + writer.hexadecimalFields)
    }

    /// Records polygons added to the scene, with each vertex's words (`addpoly`).
    ///
    /// - Parameters:
    ///   - shader: The polygons' shader.
    ///   - vertexCount: The vertices of each polygon.
    ///   - vertices: Every polygon's vertices, one after another.
    ///   - count: The number of polygons.
    public func addPolygons(shader: Int32, vertexCount: Int32, vertices: [PolygonVertex], count: Int32) {
        var writer = WordWriter()
        for vertex in vertices { vertex.write(to: &writer) }
        recording.record("addpoly\t\(shader)\t\(vertexCount)\t\(count)" + writer.hexadecimalFields)
    }

    /// Records a lighting query and returns no light (`lightforpoint`).
    ///
    /// - Parameter point: The point to light.
    /// - Returns: Zero ambient and directed light, a zero direction, and `false`, as no world lighting is read.
    public func light(at point: Vector3) -> (ambient: Vector3, directed: Vector3, direction: Vector3, isFound: Bool) {
        recording.record("lightforpoint" + point.recordedFields)
        return (.zero, .zero, .zero, false)
    }

    /// Records a dynamic light added to the scene (`addlight` or `addadditivelight`).
    ///
    /// - Parameters:
    ///   - origin: The light's centre.
    ///   - intensity: Its radius.
    ///   - colour: Its red, green and blue.
    ///   - isAdditive: Whether the light adds without the usual blending.
    public func addLight(at origin: Vector3, intensity: Float, colour: Vector3, isAdditive: Bool) {
        recording.record(
            (isAdditive ? "addadditivelight" : "addlight") + origin.recordedFields + intensity.recordedField
                + colour.recordedFields)
    }

    /// Records the scene being drawn, as the hexadecimal words of its `refdef_t` (`renderscene`).
    ///
    /// - Parameter view: The view.
    public func renderScene(_ view: RenderView) {
        var writer = WordWriter()
        writer.append(raw: view.words)
        recording.record("renderscene" + writer.hexadecimalFields)
    }

    /// Records the colour for the 2D drawing that follows (`setcolor`).
    ///
    /// - Parameter colour: The colour, or `nil` for white, written as `none`.
    public func setColour(_ colour: SIMD4<Float>?) {
        guard let colour else { return recording.record("setcolor\tnone") }
        recording.record(
            "setcolor" + colour.x.recordedField + colour.y.recordedField + colour.z.recordedField
                + colour.w.recordedField)
    }

    /// Records part of a shader's image drawn over a rectangle of the screen (`drawstretchpic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in pixels.
    ///   - y: Its top, in pixels.
    ///   - width: Its width in pixels.
    ///   - height: Its height in pixels.
    ///   - textureCoordinates: The image's part: its left, top, right and bottom.
    ///   - shader: The shader.
    public func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32
    ) {
        recording.record(
            "drawstretchpic" + x.recordedField + y.recordedField + width.recordedField + height.recordedField
                + textureCoordinates.x.recordedField + textureCoordinates.y.recordedField
                + textureCoordinates.z.recordedField + textureCoordinates.w.recordedField + "\t\(shader)")
    }

    /// Records a raw image drawn over a rectangle, with a checksum of its pixels (`drawstretchraw`).
    ///
    /// - Parameters:
    ///   - rectangle: The rectangle's left, top, width and height in pixels.
    ///   - columns: The image's width.
    ///   - rows: The image's height.
    ///   - pixels: The image's bytes.
    ///   - client: The cinematic's slot.
    ///   - isDirty: Whether the image changed since it was last uploaded.
    public func drawStretchRaw(
        rectangle: SIMD4<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32, isDirty: Bool
    ) {
        recording.record(
            "drawstretchraw\t\(rectangle.x)\t\(rectangle.y)\t\(rectangle.z)\t\(rectangle.w)\t\(columns)\t\(rows)\t"
                + pixels.recordedChecksum + "\t\(client)\t\(isDirty ? 1 : 0)")
    }

    /// Records a cinematic frame's upload, with a checksum of its pixels (`uploadcinematic`).
    ///
    /// - Parameters:
    ///   - size: The texture's width and height.
    ///   - columns: The frame's width.
    ///   - rows: The frame's height.
    ///   - pixels: The frame's bytes.
    ///   - client: The cinematic's slot.
    ///   - isDirty: Whether the frame changed since it was last uploaded.
    public func uploadCinematic(
        size: SIMD2<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32, isDirty: Bool
    ) {
        recording.record(
            "uploadcinematic\t\(size.x)\t\(size.y)\t\(columns)\t\(rows)\t" + pixels.recordedChecksum
                + "\t\(client)\t\(isDirty ? 1 : 0)")
    }

    /// Records the start of a frame (`beginframe`).
    ///
    /// - Parameter stereoFrame: Which eye: 0 for both, 1 for the left, 2 for the right.
    public func beginFrame(stereoFrame: Int32) { recording.record("beginframe\t\(stereoFrame)") }

    /// Records the end of a frame (`endframe`).
    public func endFrame() { recording.record("endframe") }
}
