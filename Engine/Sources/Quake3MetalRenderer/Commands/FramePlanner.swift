// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Foundation

/// The back end's work on the CPU: runs a frame's commands and batches its pictures into passes
/// (`RB_ExecuteRenderCommands`, `RB_SetColor`, `RB_StretchPic`, `RB_SwapBuffers`, `tr_backend.c`; `RB_BeginSurface`
/// and `RB_EndSurface`, `tr_shade.c`).
///
/// Pictures that share a material go into one batch, as id's `tess` gathered them; a new material, a full batch,
/// or the end of the frame draws the batch as one pass for each of its material's stages. The GPU work is then
/// encoded from the resulting ``FramePlan``.
///
/// ```swift
/// var planner = FramePlanner(registry: registry, identityLight: 1, milliseconds: { clock.now })
/// let plan = try planner.plan(list.takeCommands())
/// ```
public struct FramePlanner {
    /// The most vertices a batch holds (`SHADER_MAX_VERTEXES`).
    static let batchVertexCapacity = 1000

    /// The most indices a batch holds (`SHADER_MAX_INDEXES`).
    static let batchIndexCapacity = 6000

    /// The materials and their textures.
    public var registry: MaterialRegistry

    /// The light scale, 1 / 2^`r_overBrightBits` (`tr.identityLight`).
    public var identityLight: Float

    /// The engine's clock in milliseconds, read when 2D drawing starts (`ri.Milliseconds`).
    public var milliseconds: () -> Int

    /// Advances a film to the engine's time and returns its current frame, or `nil` when it has none
    /// (`ri.CIN_RunCinematic` then `ri.CIN_UploadCinematic`).
    ///
    /// The planner calls it each time it draws a video stage, with the film's number, as `R_BindAnimatedImage` did;
    /// the frame is copied into the film's texture when it is new or resized. Until the client sets this, video
    /// stages show their texture as it is.
    public var runCinematic: (Int) -> CinematicFrame? = { _ in nil }

    /// The colour of the next pictures as bytes (`backEnd.color2D`).
    var colour: SIMD4<UInt8> = [255, 255, 255, 255]

    /// A Boolean value that indicates whether 2D drawing has started this frame (`backEnd.projection2D`).
    var isTwoDimensional = false

    /// The time 2D materials run at, in seconds (`backEnd.refdef.floatTime`).
    var time: Float = 0

    /// The material the batch draws, after remapping (`tess.shader`), or `nil` before the first.
    var batchMaterial: MaterialHandle?

    /// The batch's material time (`tess.shaderTime`).
    var batchTime: Float = 0

    /// The batch's vertices.
    var batchVertices: [SurfaceVertex] = []

    /// The batch's indices.
    var batchIndices: [UInt32] = []

    /// Where the open batch is drawn: its view, its entity's space and its stages' entity; `nil` in 2D.
    var batchPlacement: BatchPlacement?

    /// The dynamic lights that touch the open batch's surfaces, one bit for each (`tess.dlightBits`).
    var batchLights = 0

    /// The space of the entity the draw list is on (`backEnd.or`), for patches' level of detail.
    var batchOrientation = Orientation.world(viewOrigin: .zero)

    /// The fog volume the open batch is in (`tess.fogNum`); 0 for none.
    var batchFog = 0

    /// What the back end counted in the last plan, for `r_speeds` (`backEnd.pc`).
    public internal(set) var speeds = BackEndSpeeds()

    /// The flares of the last frames, kept to fade them (`r_activeFlares`).
    var flares = FlareTracker()

    /// What the GPU found for the last plan's flare tests, which the next ``plan(_:)`` uses.
    ///
    /// One value per test, `true` where the flare was in view. Empty when the plan made none, or the answers
    /// weren't read.
    public var flareResults: [Bool] = []

    /// The number of flare tests the last plan made, whose answers ``flareResults`` takes.
    public var pendingFlareTests: Int { flares.tests.count }

    /// The polygons of the frame's scenes, which draw surfaces name by index.
    public var polygons: [ScenePolygon] = []

    /// The view being drawn's lights, in the space of the entity being drawn (`R_TransformDlights`).
    var viewLights: [DynamicLight] = []

    /// Every view's draw surfaces, as the front end sorted them; a draw-surfaces command names its range.
    public var drawSurfaces: [DrawSurface] = []

    /// The world being drawn, if a map is loaded.
    public var world: RenderWorld?

    /// The models and skins that draw surfaces of mesh models name.
    public var models = RenderModels()

    /// How the world is drawn: `r_lodCurveError`, `r_fastsky` and the rest.
    public var worldSettings = WorldSettings()

    /// The pointer movement and rates the frame's commands were made with; `nil` when the mouse doesn't turn the view.
    ///
    /// The scene renderer sets it as it finishes a frame. Under `r_lateLatch` the first view of the
    /// world gets a ``LatchedView`` from it (``FramePlan/latch``).
    public var latchBasis: ViewLatch.Basis?

    /// The loaded world's volumetric fog, or `nil` when fog isn't volumetric or the world has none.
    ///
    /// The scene renderer sets it when a world loads; the planner then plans each frame's ``FramePlan/volume``,
    /// ``FramePlan/sun`` and ``FramePlan/lightShadows``.
    public var volumetric: VolumetricSetup?

    /// The loaded world's casters for model shadows, or `nil` when `cg_shadows` was neither 4 nor 5 when it loaded.
    ///
    /// The scene renderer sets it when a world loads. Under 4 (doc D-22) the planner copies the casters near each
    /// of a frame's ``FramePlan/modelShadows`` into the frame; under 5 (D-23) it ends each repaired volume at the
    /// first of them under its model.
    public var modelShadowWorld: ShadowCasters?

    /// The size of the screen in pixels, which turns id's bottom-up viewports into Metal's top-down ones.
    public var screenSize = SIMD2<Int>(640, 480)

    /// The plan being made.
    var frame = FramePlan()

    /// The frame's `cg_shadows 5` volumes still to build, in the order their batches came
    /// (``finishClosedShadows()``).
    var closedShadowJobs: [ClosedShadowJob] = []

    /// The cloud dome's texture coordinates for each cloud height drawn so far (``SkyMaths/cloudCoordinates(height:)``).
    var cloudTables: [Float: [[SIMD2<Float>]]] = [:]

    /// The size each film's `*scratch` texture has now, by film (`image_t` `width` and `height`); 16 × 16 until a
    /// film gives it frames.
    var scratchSizes: [Int: SIMD2<Int>] = [:]

    /// Creates a planner.
    ///
    /// - Parameters:
    ///   - registry: The materials.
    ///   - identityLight: The light scale.
    ///   - milliseconds: The engine's clock.
    public init(registry: MaterialRegistry, identityLight: Float, milliseconds: @escaping () -> Int) {
        self.registry = registry
        self.identityLight = identityLight
        self.milliseconds = milliseconds
    }

    /// Runs a frame's commands and returns its passes.
    ///
    /// The planner keeps the colour from frame to frame, as id's back end did.
    ///
    /// - Parameter commands: The commands, in order.
    /// - Returns: The plan.
    /// - Throws: `EngineError.drop` for a stage id's back end stopped the game at.
    public mutating func plan(_ commands: [RenderCommand]) throws(EngineError) -> FramePlan {
        frame.removeAll()
        closedShadowJobs.removeAll(keepingCapacity: true)
        speeds = BackEndSpeeds()
        flares.beginFrame(results: flareResults)
        flareResults = []
        for command in commands {
            switch command {
            case .setColour(let rgba):
                // RB_SetColor stores each channel × 255 in a byte.
                colour = SIMD4(
                    CConversion.byte(rgba.x * 255), CConversion.byte(rgba.y * 255), CConversion.byte(rgba.z * 255),
                    CConversion.byte(rgba.w * 255))
            case .stretchPicture(let picture): try add(picture)
            case .drawBuffer: isTwoDimensional = false
            case .swapBuffers:
                try endBatch()
                isTwoDimensional = false
                frame.isShown = true
            case .stretchRaw(let rectangle, let picture): try drawRaw(picture, over: rectangle)
            case .uploadCinematic(let picture): try upload(picture)
            case .drawSurfaces(let view):
                try drawSurfaces(view)
                // RE_RenderScene numbers the frame's scenes; a portal's view shares its scene's number.
                flares.sceneNumber += 1
            case .screenshot(let request):
                // RB_TakeScreenshotCmd reads the frame without drawing the open batch first.
                frame.screenshot = (request, frame.draws.count)
            }
        }
        try endBatch()
        finishClosedShadows()
        return frame
    }

    /// Starts a batch of a material (`RB_BeginSurface`).
    ///
    /// - Parameter handle: The material asked for; the batch draws its remapping, if any.
    mutating func begin(_ handle: MaterialHandle) {
        let material = registry[registry[handle].remapped ?? handle]
        batchMaterial = material.handle
        batchLights = 0
        batchVertices.removeAll(keepingCapacity: true)
        batchIndices.removeAll(keepingCapacity: true)
        batchTime = time - material.timeOffset
        if material.clampTime != 0 && batchTime >= material.clampTime { batchTime = material.clampTime }
    }

    /// Draws the batch as one pass for each stage of its material, and empties it (`RB_EndSurface` with
    /// `RB_StageIteratorGeneric`).
    ///
    /// - Throws: `EngineError.drop` for a stage whose waves id couldn't evaluate.
    mutating func endBatch() throws(EngineError) {
        guard let handle = batchMaterial, !batchIndices.isEmpty else { return }
        defer {
            batchVertices.removeAll(keepingCapacity: true)
            batchIndices.removeAll(keepingCapacity: true)
            batchLights = 0
        }
        let material = registry[handle]
        speeds.batches += 1
        speeds.vertices += batchVertices.count
        speeds.indexes += batchIndices.count
        speeds.totalIndexes += batchIndices.count * material.unfoggedPassCount
        var placement = batchPlacement ?? .twoDimensional
        // Decided on the batch as it came, before the sky puts its clouds in place of its triangles.
        let readsVolume = batchPlacement != nil && batchReadsVolume(material, placement: placement)
        let isSky = batchPlacement != nil && material.iterator == .sky
        if isSky {
            // RB_StageIteratorSky: nothing with r_fastsky, else the box and then the clouds, at the far end.
            if worldSettings.usesFastSky { return }
            placement.depthRange = worldSettings.showsSky ? .nearest : .sky
            try prepareSky(
                material, placement: placement, depthRange: placement.depthRange, readsVolume: readsVolume)
        }
        if handle == registry.shadowMaterial, batchPlacement != nil {
            addShadowVolume(placement: placement)
            return
        }
        let deforms = try runDeforms(material, placement: placement)
        // Text can leave nothing to draw.
        guard !batchIndices.isEmpty else { return }
        var scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        scene.fog = batchFogVectors(placement)
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        frame.vertices += batchVertices
        frame.indices += batchIndices
        if let deforms {
            frame.deforms.append(DeformDraw(vertices: vertexStart..<frame.vertices.count, program: deforms))
        }
        let keys = material.pipelineKeys
        for (number, stage) in material.stages.enumerated() {
            var program = try StageProgram(stage, of: material, scene: scene, vertexCount: batchVertices.count)
            let key =
                readsVolume
                ? volumeFogged(&program, stage: stage, key: keys[number], fades: !isSky)
                : pixelFogged(&program, key: keys[number])
            let (texture, film) = boundTexture(stage.bundle)
            // R_BindAnimatedImage runs a video stage's film and copies its frame before the stage draws.
            if let film, let picture = runCinematic(film) { try upload(picture) }
            frame.draws.append(
                StageDraw(
                    material: handle, stage: number, program: program, key: key,
                    writesDepth: stage.writesDepth, depthTest: stage.depthTest, culling: material.culling,
                    texture0: texture, texture1: stage.secondBundle.map { boundTexture($0).texture },
                    film: film, vertices: vertexStart..<frame.vertices.count,
                    indices: indexStart..<frame.indices.count, transform: placement.transform,
                    view: placement.view, hasPolygonOffset: material.hasPolygonOffset,
                    depthRange: placement.depthRange))
        }
        addShadowCaster(
            material, placement: placement, vertices: vertexStart..<frame.vertices.count,
            indices: indexStart..<frame.indices.count)
        addModelShadowCaster(
            material, placement: placement, vertices: vertexStart..<frame.vertices.count,
            indices: indexStart..<frame.indices.count)
        if batchLights != 0, batchPlacement != nil {
            try addLightPasses(material, vertexStart: vertexStart, deforms: deforms)
        }
        if !isSky {
            addModelShadowReceiver(
                material, placement: placement, vertices: vertexStart..<frame.vertices.count,
                indices: indexStart..<frame.indices.count)
        }
        if readsVolume {
            addVolumeFogPass(
                material, placement: placement, isSky: isSky, vertices: vertexStart..<frame.vertices.count,
                indices: indexStart..<frame.indices.count)
        } else if let fog = scene.fog, material.fogPass != .none {
            addFogPass(
                material, fog: fog, placement: placement, vertices: vertexStart..<frame.vertices.count,
                indices: indexStart..<frame.indices.count)
        }
        try addDebugViews(
            material, placement: placement, vertices: vertexStart..<(vertexStart + batchVertices.count),
            indices: indexStart..<(indexStart + batchIndices.count), deforms: deforms)
    }

    /// Returns the texture a bundle shows at the batch's time (`R_BindAnimatedImage`, `tr_shade.c`).
    ///
    /// - Parameter bundle: The bundle.
    /// - Returns: The texture, and the cinematic to run first when a film plays in it.
    func boundTexture(_ bundle: TextureBundle) -> (texture: TextureHandle, film: Int?) {
        let textures = bundle.textures
        // GL_Bind falls back to the default image for a stage without one.
        guard let first = textures.first else { return (registry.textures.builtIn.defaultTexture, nil) }
        if bundle.isVideo { return (first, registry.textures.builtIn.scratch.firstIndex(of: first)) }
        guard textures.count > 1 else { return (first, nil) }
        // id's sum lines animations up with waves of the same frequency: a table index, then down 10 bits.
        var index = CConversion.truncated(batchTime * bundle.imagesPerSecond * Float(WaveTables.size)) >> 10
        if index < 0 { index = 0 }
        return (textures[Int(index) % textures.count], nil)
    }
}
