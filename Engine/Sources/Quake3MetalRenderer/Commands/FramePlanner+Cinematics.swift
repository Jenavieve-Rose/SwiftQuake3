// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension FramePlanner {
    /// Draws a film's frame over a rectangle (`RE_StretchRaw`, `tr_backend.c`).
    ///
    /// id ran the queued commands first (`R_SyncRenderThread`), but that leaves the open batch undrawn: pictures
    /// still in it are drawn after the film's frame, and later pictures of the same material join them. Then it
    /// put the frame in the film's texture and drew it at once with 2D's state, coloured by the light scale, its
    /// texture coordinates half a texel inside the edges.
    ///
    /// - Parameters:
    ///   - picture: The frame.
    ///   - rectangle: The left, top, width and height in pixels.
    /// - Throws: `EngineError.drop` when the frame's sides aren't powers of 2, or the film's number has no texture.
    mutating func drawRaw(_ picture: CinematicFrame, over rectangle: SIMD4<Int32>) throws(EngineError) {
        let isPowerOfTwo = { (side: Int) in side > 0 && side & (side - 1) == 0 }
        guard isPowerOfTwo(picture.columns), isPowerOfTwo(picture.rows) else {
            throw EngineError.drop("Draw_StretchRaw: size not a power of 2: \(picture.columns) by \(picture.rows)")
        }
        let texture = try upload(picture)
        // RB_SetGL2D.
        isTwoDimensional = true
        time = Float(milliseconds()) * 0.001
        let columns = Float(picture.columns)
        let rows = Float(picture.rows)
        let low = SIMD2(0.5 / columns, 0.5 / rows)
        let high = SIMD2((columns - 0.5) / columns, (rows - 0.5) / rows)
        let place = SIMD4<Float>(rectangle)
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(place.x, place.y), low),
            (SIMD2(place.x + place.z, place.y), SIMD2(high.x, low.y)),
            (SIMD2(place.x + place.z, place.y + place.w), high),
            (SIMD2(place.x, place.y + place.w), SIMD2(low.x, high.y)),
        ]
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        frame.vertices += corners.map { corner, coordinates in
            SurfaceVertex(position: Vector3(corner.x, corner.y, 0), normal: .zero, texture: coordinates, colour: .zero)
        }
        frame.indices += [3, 0, 2, 2, 0, 1]
        let stage = Self.rawStage(texture)
        let material = registry[registry.defaultMaterial]
        let scene = StageScene(
            time: time, identityLight: identityLight, viewOrigin: .zero,
            entity: StageEntity(colour: .zero, lightDirection: .zero))
        frame.draws.append(
            StageDraw(
                material: material.handle, stage: 0,
                program: try StageProgram(stage, of: material, scene: scene, vertexCount: 4), key: Self.rawKey,
                writesDepth: false, depthTest: .disabled, culling: .none, texture0: texture, texture1: nil, film: nil,
                vertices: vertexStart..<frame.vertices.count, indices: indexStart..<frame.indices.count))
    }

    /// Puts a film's frame in its texture when it has a new size or new pixels (`RE_UploadCinematic`).
    ///
    /// - Parameter picture: The frame.
    /// - Returns: The film's texture.
    /// - Throws: `EngineError.drop` when the film's number has no texture or the pixels don't fill the frame.
    @discardableResult
    mutating func upload(_ picture: CinematicFrame) throws(EngineError) -> TextureHandle {
        let scratch = registry.textures.builtIn.scratch
        guard scratch.indices.contains(picture.client) else {
            throw EngineError.drop("No cinematic texture for film \(picture.client)")
        }
        guard picture.columns > 0, picture.rows > 0, picture.pixels.count == picture.columns * picture.rows * 4 else {
            throw EngineError.drop(
                "A cinematic frame of \(picture.columns) by \(picture.rows) has \(picture.pixels.count) bytes")
        }
        let size = SIMD2(picture.columns, picture.rows)
        let current = scratchSizes[picture.client] ?? SIMD2(repeating: BuiltInImage.defaultSize)
        if size != current || picture.isDirty {
            scratchSizes[picture.client] = size
            frame.uploads.append(
                CinematicUpload(texture: scratch[picture.client], frame: picture, beforeDraw: frame.draws.count))
        }
        return scratch[picture.client]
    }

    /// The pipeline a film's frame is drawn with: 2D's blend (`RB_SetGL2D`), which the texture's alpha of 1 leaves
    /// opaque.
    static let rawKey = PipelineKey(sourceBlend: .sourceAlpha, destinationBlend: .oneMinusSourceAlpha)

    /// Returns the stage a film's frame is drawn with: its texture times the light scale, at the vertices'
    /// texture coordinates.
    ///
    /// - Parameter texture: The film's texture.
    /// - Returns: The stage.
    static func rawStage(_ texture: TextureHandle) -> CompiledStage {
        var stage = CompiledStage()
        stage.bundle.textures = [texture]
        stage.bundle.coordinates = .surface
        stage.colour = .identityLighting
        stage.alpha = .identity
        stage.sourceBlend = .sourceAlpha
        stage.destinationBlend = .oneMinusSourceAlpha
        stage.depthTest = .disabled
        return stage
    }
}
