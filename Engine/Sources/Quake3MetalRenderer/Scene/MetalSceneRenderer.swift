// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Client
public import Quake3Commands
public import Quake3Foundation

/// The client's renderer on Metal: what id's `refexport_t` did (`tr_public.h`), built from this module's parts.
///
/// Registration (`RE_BeginRegistration`) makes the texture and material registries anew, as id's `R_Init` did,
/// and every image and pipeline a registration needs is sent to the GPU before it returns. Between `beginFrame` and
/// `endFrame` the 2D calls fill a ``RenderCommandList``; `endFrame` plans it (``FramePlanner``) and draws it
/// (``MetalRenderer/drawFrame(_:encoder:textures:registry:)``).
///
/// The world, models, skins and the scene are later chunks (10.1 to 11.7). Until they are ported, their calls go to
/// a ``RecordingRenderer``, which answers the game modules' questions as id's renderer does and draws nothing.
///
/// id's renderer stopped the level from inside a call (`ri.Error`); the calls here keep the error for
/// ``takeError()``, and what was printed for ``takeNotices()``.
///
/// ```swift
/// let scene = try MetalSceneRenderer(renderer: renderer, assets: assets, milliseconds: { clock.milliseconds })
/// let configuration = scene.beginRegistration()
/// scene.beginFrame(stereoFrame: 0)
/// scene.drawStretchPicture(x: 0, y: 0, width: 640, height: 480, textureCoordinates: [0, 0, 1, 1], shader: 1)
/// scene.endFrame()
/// ```
public final class MetalSceneRenderer: SceneRenderer {
    /// The device, queue and frame targets.
    public let renderer: MetalRenderer

    /// The game's files.
    let assets: GameAssets

    /// The texture cvars, read at each registration as `R_Init` read them.
    public var textureSettings = TextureSettings()

    /// The material cvars, read at each registration.
    public var materialSettings = MaterialSettings()

    /// The engine's clock in milliseconds (`ri.Milliseconds`).
    let milliseconds: @Sendable () -> Int

    /// The answers about the world and models until chunks 10.1 to 11.7 replace them.
    let stand: RecordingRenderer

    /// The stand-in's call recording, emptied after each frame.
    let standRecording = CallRecording()

    /// The textures on the GPU.
    let cache: TextureCache

    /// The material pipelines, kept across registrations.
    let pipelines: MaterialPipelines

    /// The frame encoder.
    let encoder: FrameEncoder

    /// The materials and textures of this registration, or `nil` before the first (`tr.shaders`, `tr.images`).
    var materials: MaterialRegistry?

    /// The fonts of this registration.
    var fonts = FontRegistry()

    /// The back end's CPU half, made at registration.
    var planner: FramePlanner?

    /// Starts the film a material's video stage names and returns its number, or `nil` when it can't
    /// (`ri.CIN_PlayCinematic`).
    ///
    /// The client sets it when it can play films (chunk 13.5); materials registered after take it. Until then no
    /// film starts, and video stages show their texture as it is.
    public var startCinematic: @Sendable (String) -> Int? = { _ in nil }

    /// Advances a film and returns its current frame, or `nil` when it has none (`ri.CIN_RunCinematic` and
    /// `ri.CIN_UploadCinematic`).
    ///
    /// The planner made at the next registration calls it whenever it draws a video stage.
    public var runCinematic: @Sendable (Int) -> CinematicFrame? = { _ in nil }

    /// The frame's commands.
    var commands = RenderCommandList()

    /// A Boolean value that indicates whether a registration has started and no shutdown followed it
    /// (`tr.registered`).
    public private(set) var isRegistered = false

    /// The error that stopped a call, kept for ``takeError()``.
    var pendingError: EngineError?

    /// What was printed since the last ``takeNotices()``.
    var notices: [ConsoleNotice] = []

    /// The number each kind of numbered screenshot tries next, absent before the first (`lastNumber` in
    /// `R_ScreenShot_f` and `R_ScreenShotJPEG_f`).
    var lastScreenshotNumber: [ScreenshotFormat: Int] = [:]

    /// The loaded map's name without its folder and extension (`tr.world->baseName`), for levelshots.
    var worldBaseName: String?

    /// How the world is loaded and drawn: `r_subdivisions`, `r_vertexLight`, `r_fastsky` and the rest.
    ///
    /// A change to a loading setting takes effect at the next map; the others at the next view.
    public var worldSettings = WorldSettings()

    /// The loaded map's renderer data, or `nil` before `loadWorld` (`tr.world`).
    var world: RenderWorld?

    /// The models the client registered and the map's brush models, by handle (`tr.models`).
    var models = RenderModels()

    /// The frame's scenes: entities, lights and polygons.
    var scene = SceneLists()

    /// Turns each scene into a sorted list of draw surfaces.
    var frontEnd = ViewFrontEnd(settings: WorldSettings())

    /// The display gamma the renderer's ramp was last made for (`r_gamma`), or `nil` before the first.
    var rampGamma: Float?

    /// The texels the last frame's textures hold, which `r_speeds 1` prints as `mtex`.
    var lastImageBytes = 0

    /// Makes the renderer's lasting parts: the texture cache, the pipelines and the frame encoder.
    ///
    /// - Parameters:
    ///   - renderer: The renderer.
    ///   - assets: The game's files.
    ///   - milliseconds: The engine's clock, which 2D materials animate by.
    /// - Throws: `EngineError.fatal` when Metal can't make them.
    public init(renderer: MetalRenderer, assets: GameAssets, milliseconds: @escaping @Sendable () -> Int)
        throws(EngineError)
    {
        self.renderer = renderer
        self.assets = assets
        self.milliseconds = milliseconds
        stand = RecordingRenderer(files: assets.files, recording: standRecording)
        cache = try TextureCache(renderer: renderer)
        pipelines = try MaterialPipelines(renderer: renderer)
        encoder = try FrameEncoder(renderer: renderer, pipelines: pipelines)
    }

    /// Starts a registration: new registries, the screen's configuration, and id's first, empty picture
    /// (`RE_BeginRegistration`, `tr_model.c`).
    ///
    /// - Returns: The configuration.
    public func beginRegistration() -> RendererConfiguration {
        _ = stand.beginRegistration()
        if isRegistered { release() }
        let size = renderer.targets.size
        do {
            let textures = try TextureRegistry(settings: textureSettings, assets: assets)
            var materials = try MaterialRegistry(
                settings: materialSettings, textures: textures, library: try assets.materials())
            materials.startCinematic = startCinematic
            planner = FramePlanner(
                registry: materials, identityLight: textures.mappings.identityLight, milliseconds: milliseconds)
            planner?.runCinematic = runCinematic
            setDisplayRamp(textures.mappings)
            self.materials = materials
            isRegistered = true
            try sendToGPU()
        } catch {
            pendingError = error
        }
        // "for some reason the first stretch pic is never drawn": id adds one of nothing.
        commands.add(
            .stretchPicture(
                StretchPicture(
                    material: MaterialHandle(rawValue: 0), rectangle: .zero, textureCoordinates: [0, 0, 1, 1])))
        var configuration = RendererConfiguration()
        configuration.rendererName = "SwiftQuake3 Metal renderer"
        configuration.vendorName = "Apple"
        configuration.versionName = "Metal 4"
        configuration.maximumTextureSize = Int32(textureSettings.maximumTextureSize)
        configuration.maximumActiveTextures = 2
        configuration.colourBits = Int32(textureSettings.colorBits)
        configuration.depthBits = 24
        configuration.stencilBits = 8
        configuration.supportsGamma = textureSettings.deviceSupportsGamma ? 1 : 0
        configuration.width = Int32(size.width)
        configuration.height = Int32(size.height)
        configuration.windowAspect = Float(size.width) / Float(max(size.height, 1))
        configuration.displayFrequency = 60
        configuration.isFullscreen = textureSettings.isFullscreen ? 1 : 0
        return configuration
    }

    /// Ends a registration (`RE_EndRegistration`); everything it made is already on the GPU.
    ///
    /// id drew every image once here (`RB_ShowImages`) so the driver would load them; Metal textures are resident
    /// already.
    public func endRegistration() { stand.endRegistration() }

    /// Stops the renderer: its textures, materials and fonts go (`RE_Shutdown`, `tr_init.c`).
    ///
    /// - Parameter destroyingWindow: Whether the window goes too; the window belongs to the app here.
    public func shutdown(destroyingWindow: Bool) {
        stand.shutdown(destroyingWindow: destroyingWindow)
        if isRegistered { release() }
        notices.append(ConsoleNotice("RE_Shutdown( \(destroyingWindow ? 1 : 0) )\n"))
    }

    /// Lets go of the registration's resources once the GPU has finished with them (`R_ShutdownCommandBuffers`,
    /// `R_DeleteTextures`).
    func release() {
        do {
            try renderer.waitUntilIdle()
        } catch {
            pendingError = error
        }
        cache.removeAll()
        materials = nil
        world = nil
        models.reset()
        scene.beginFrame()
        frontEnd = ViewFrontEnd(settings: worldSettings)
        planner = nil
        fonts.removeAll()
        _ = commands.takeCommands()
        isRegistered = false
    }

    /// Sets the final pass's ramp from colour mappings (`R_SetColorMappings`, `GLimp_SetGamma`).
    ///
    /// Without a device ramp (`deviceSupportsGamma` off) the frame is shown as it is, as id left the display
    /// alone then.
    ///
    /// - Parameter mappings: The mappings, whose gamma table includes the overbright shift.
    func setDisplayRamp(_ mappings: ColorMappings) {
        renderer.displayRamp = textureSettings.deviceSupportsGamma ? mappings.gammaTable : Array(0...255)
        rampGamma = textureSettings.gamma
    }

    /// Sends what registrations made since the last call to the GPU: new textures, and pipelines for new keys.
    ///
    /// - Throws: `EngineError.fatal` when Metal can't make them.
    func sendToGPU() throws(EngineError) {
        guard var materials else { return }
        let uploads = materials.takePendingUploads()
        let keys = materials.takePendingPipelineKeys()
        notices += materials.textures.takeNotices() + materials.takeNotices()
        self.materials = materials
        planner?.registry = materials
        try cache.upload(uploads)
        try pipelines.prepare(keys)
    }

    /// Returns the error that stopped a call since the last time, and forgets it.
    ///
    /// - Returns: The error, or `nil`.
    public func takeError() -> EngineError? {
        defer { pendingError = nil }
        return pendingError
    }

    /// Returns what was printed since the last call, and forgets it.
    ///
    /// - Returns: The notices, in order.
    public func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices + fonts.takeNotices()
    }
}
