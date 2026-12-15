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

    /// The colour of the next pictures as bytes (`backEnd.color2D`).
    private var colour: SIMD4<UInt8> = [255, 255, 255, 255]

    /// A Boolean value that indicates whether 2D drawing has started this frame (`backEnd.projection2D`).
    var isTwoDimensional = false

    /// The time 2D materials run at, in seconds (`backEnd.refdef.floatTime`).
    var time: Float = 0

    /// The material the batch draws, after remapping (`tess.shader`), or `nil` before the first.
    var batchMaterial: MaterialHandle?

    /// The batch's material time (`tess.shaderTime`).
    private var batchTime: Float = 0

    /// The batch's vertices.
    private var batchVertices: [SurfaceVertex] = []

    /// The batch's indices.
    private var batchIndices: [UInt32] = []

    /// The plan being made.
    var frame = FramePlan()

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
        frame = FramePlan()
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
            case .screenshot(let request):
                // RB_TakeScreenshotCmd reads the frame without drawing the open batch first.
                frame.screenshot = (request, frame.draws.count)
            }
        }
        try endBatch()
        return frame
    }

    /// Adds a picture to the batch, starting a new one for another material (`RB_StretchPic`).
    ///
    /// - Parameter picture: The picture.
    /// - Throws: `EngineError.drop` from drawing a full batch.
    private mutating func add(_ picture: StretchPicture) throws(EngineError) {
        if !isTwoDimensional {
            // RB_SetGL2D.
            isTwoDimensional = true
            time = Float(milliseconds()) * 0.001
        }
        // id compares with the batch's material after remapping, so a remapped one starts a batch every time.
        if picture.material != batchMaterial {
            try endBatch()
            begin(picture.material)
        }
        if batchVertices.count + 4 >= Self.batchVertexCapacity || batchIndices.count + 6 >= Self.batchIndexCapacity {
            // RB_CHECKOVERFLOW.
            try endBatch()
            if let material = batchMaterial { begin(material) }
        }
        let first = UInt32(batchVertices.count)
        batchIndices += [first + 3, first + 0, first + 2, first + 2, first + 0, first + 1]
        let rectangle = picture.rectangle
        let st = picture.textureCoordinates
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(rectangle.x, rectangle.y), SIMD2(st.x, st.y)),
            (SIMD2(rectangle.x + rectangle.z, rectangle.y), SIMD2(st.z, st.y)),
            (SIMD2(rectangle.x + rectangle.z, rectangle.y + rectangle.w), SIMD2(st.z, st.w)),
            (SIMD2(rectangle.x, rectangle.y + rectangle.w), SIMD2(st.x, st.w)),
        ]
        for (place, coordinates) in corners {
            batchVertices.append(
                SurfaceVertex(
                    position: Vector3(place.x, place.y, 0), normal: .zero, texture: coordinates, colour: colour))
        }
    }

    /// Starts a batch of a material (`RB_BeginSurface`).
    ///
    /// - Parameter handle: The material asked for; the batch draws its remapping, if any.
    private mutating func begin(_ handle: MaterialHandle) {
        let material = registry[registry[handle].remapped ?? handle]
        batchMaterial = material.handle
        batchVertices = []
        batchIndices = []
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
            batchVertices = []
            batchIndices = []
        }
        let material = registry[handle]
        // The world's entity in 2D is backEnd.entity2D, which id never fills: every field is 0.
        let entity = StageEntity(colour: .zero, lightDirection: .zero)
        let scene = StageScene(time: batchTime, identityLight: identityLight, viewOrigin: .zero, entity: entity)
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        frame.vertices += batchVertices
        frame.indices += batchIndices
        let keys = material.pipelineKeys
        for (number, stage) in material.stages.enumerated() {
            let program = try StageProgram(stage, of: material, scene: scene, vertexCount: batchVertices.count)
            let (texture, film) = boundTexture(stage.bundle)
            frame.draws.append(
                StageDraw(
                    material: handle, stage: number, program: program, key: keys[number],
                    writesDepth: stage.writesDepth, depthTest: stage.depthTest, culling: material.culling,
                    texture0: texture, texture1: stage.secondBundle.map { boundTexture($0).texture },
                    film: film, vertices: vertexStart..<frame.vertices.count,
                    indices: indexStart..<frame.indices.count))
        }
    }

    /// Returns the texture a bundle shows at the batch's time (`R_BindAnimatedImage`, `tr_shade.c`).
    ///
    /// - Parameter bundle: The bundle.
    /// - Returns: The texture, and the cinematic to run first when a film plays in it.
    private func boundTexture(_ bundle: TextureBundle) -> (texture: TextureHandle, film: Int?) {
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
