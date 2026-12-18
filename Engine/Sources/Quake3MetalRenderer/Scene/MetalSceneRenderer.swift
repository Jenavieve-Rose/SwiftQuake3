// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Client
public import Quake3Commands
public import Quake3Foundation
import Synchronization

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

    /// The loaded map's entity text, from its start, or `nil` before a map is loaded (`s_worldData.entityString`).
    var entityText: ScriptTokenizer?

    /// Where ``nextEntityToken(capacity:)`` reads the entity text next (`s_worldData.entityParsePoint`).
    var entityCursor = ScriptTokenizer(bytes: [])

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
    /// ``attach(to:)`` sets it to the client's films; materials registered after take it. Without a client no film
    /// starts, and video stages show their texture as it is.
    public var startCinematic: (String) -> Int? = { _ in nil }

    /// Advances a film and returns its current frame, or `nil` when it has none (`ri.CIN_RunCinematic` and
    /// `ri.CIN_UploadCinematic`).
    ///
    /// The planner made at the next registration calls it whenever it draws a video stage, during
    /// ``endFrame()`` on the client's actor.
    public var runCinematic: (Int) -> CinematicFrame? = { _ in nil }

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

    /// A Boolean value that indicates whether a frame's back half runs on the ``RenderActor`` while the client
    /// builds the next frame (`r_smp 1`), rather than before ``endFrame()`` returns.
    ///
    /// Both give the same pictures; the pipeline shows each one a frame later and overlaps the game with the
    /// GPU's encoding (design doc 13.8, D-11).
    ///
    /// Pipelined, the render thread also plans each frame (``UnplannedFrame``) unless a material plays a film
    /// (``hasShaderFilms``), so the planner's notices and errors reach the client a frame later, as with id's
    /// render thread (owner's call, 18 Dec 2026).
    ///
    /// Once ``attach(to:)`` is called, each registration reads it from `r_smp`, which is latched as in id.
    public var isPipelined = false

    /// The anisotropy of mipmapped textures, 1 (none, as in 1.32b) to 16, which each registration reads from
    /// `r_ext_texture_filter_anisotropic` and `r_ext_max_anisotropy` and gives the samplers.
    public var maximumAnisotropy = 1

    /// The samples a pixel is asked to have, which each registration reads from `r_ext_multisample` and the
    /// renderer lowers to what the device supports; 0 and 1 are no multisampling, as in 1.32b.
    public var requestedSampleCount = 1

    /// A Boolean value that indicates whether a material of this registration plays a film.
    ///
    /// A film's frames are decoded by the client as a stage is drawn, so frames are planned on the client's actor
    /// once one has started, even when ``isPipelined`` is set.
    var hasShaderFilms = false

    /// The latch whose mouse movement turns the player's view just before the GPU gets a frame
    /// (`r_lateLatch`, ``LatchedView``), or `nil` for a renderer that never turns it.
    ///
    /// The app gives the renderer its host's latch before the first frame. Setting it waits for the back end
    /// and hands it to the encoder, which reads it as it copies each frame to the GPU.
    ///
    /// ```swift
    /// scene.viewLatch = link.viewLatch
    /// ```
    public var viewLatch: ViewLatch? {
        didSet {
            syncBackEnd()
            encoder.viewLatch = viewLatch
        }
    }

    /// The back end that runs frames when ``isPipelined`` is set.
    let backEnd = RenderBackEnd()

    /// A Boolean value that indicates whether a frame was handed to ``backEnd`` and not yet waited for.
    var isBackEndBusy = false

    /// The size the window asks the next registration to draw at, or `nil` when the app doesn't resize.
    ///
    /// The app keeps the same request and sets it when its view changes size, then asks for a `vid_restart`;
    /// the restart's registration resizes the surface, so the cgame and the menus learn the new size from the
    /// configuration it returns, as id's new mode did.
    public var sizeRequest: SurfaceSizeRequest?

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

    /// The client whose console variables set the renderer, once ``attach(to:)`` is called.
    ///
    /// The client keeps the renderer, so the renderer keeps only a weak reference back.
    weak var client: GameClient?

    /// The value of `r_textureMode` last applied, or `nil` before the first frame after ``attach(to:)``
    /// (`r_textureMode->modified` in `RE_BeginFrame`).
    var appliedTextureMode: String?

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
        cache = try TextureCache(renderer: renderer)
        pipelines = try MaterialPipelines(renderer: renderer)
        encoder = try FrameEncoder(renderer: renderer, pipelines: pipelines)
    }

    /// Starts a registration: new registries, the screen's configuration, and id's first, empty picture
    /// (`RE_BeginRegistration`, `tr_model.c`).
    ///
    /// - Returns: The configuration.
    public func beginRegistration() -> RendererConfiguration {
        entityText = nil
        entityCursor = ScriptTokenizer(bytes: [])
        // R_Init calls R_Register, whose Cvar_Get calls apply what the console latched.
        readRegistrationVariables()
        if isRegistered { release() }
        syncBackEnd()
        do {
            if let requested = sizeRequest?.size.withLock({ $0 }) { try renderer.resize(to: requested) }
            // The back end is idle: the targets, the samplers, the view clear and fog's pipelines change only here.
            try renderer.setSampleCount(requestedSampleCount)
            try encoder.matchSampleCount()
            try pipelines.setCompilesPixelFog(worldSettings.fog.isPerPixel)
            try pipelines.setCompilesVolumeFog(worldSettings.fog == .volumetric)
            try cache.setMaximumAnisotropy(maximumAnisotropy)
        } catch {
            pendingError = error
        }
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
        return configuration(size: size)
    }

    /// Returns what the renderer tells the modules about the display (`glConfig`), which `gfxinfo` also prints.
    ///
    /// - Parameter size: The surface's size in pixels.
    /// - Returns: The configuration.
    func configuration(size: PixelSize) -> RendererConfiguration {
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
    public func endRegistration() {}

    /// Stops the renderer: its textures, materials and fonts go (`RE_Shutdown`, `tr_init.c`).
    ///
    /// - Parameter destroyingWindow: Whether the window goes too; the window belongs to the app here.
    public func shutdown(destroyingWindow: Bool) {
        if isRegistered { release() }
        notices.append(ConsoleNotice("RE_Shutdown( \(destroyingWindow ? 1 : 0) )\n"))
    }

    /// Lets go of the registration's resources once the GPU has finished with them (`R_ShutdownCommandBuffers`,
    /// `R_DeleteTextures`).
    func release() {
        syncBackEnd()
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
        hasShaderFilms = false
        fonts.removeAll()
        _ = commands.takeCommands()
        isRegistered = false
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
