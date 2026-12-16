// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_flares.c`.

import Quake3Assets
import Quake3Foundation
import simd

extension FramePlanner {
    /// How much nearer than a flare the frame's surface under it may be and still not hide it, in world units.
    static let flareDepthAllowance: Float = 24

    /// Adds a world flare a view sees, when `r_flares` is on (`RB_AddFlare`, called as `RB_SurfaceFlare` would).
    ///
    /// A flare whose centre is outside the view, or not in front of it, is left out. id's 1.32b compiled its
    /// `RB_SurfaceFlare` empty, so it never added a map's flares: they show only with `r_flares 1`, which the port
    /// honours (see `Reference/DIFFERENCES.md`).
    ///
    /// - Parameters:
    ///   - flare: The flare.
    ///   - surface: Its surface's index in ``RenderWorld/surfaces``.
    ///   - parameters: The view's parameters.
    ///   - time: The view's time in milliseconds.
    mutating func addFlare(_ flare: WorldFlare, surface: Int, in parameters: ViewParameters, time: Int32) {
        guard worldSettings.drawsFlares else { return }
        speeds.flareAdds += 1
        let projection = FlareProjection(parameters, zNear: worldSettings.nearDistance)
        guard let (window, eyeZ) = projection.place(flare.origin) else { return }
        let key = FlareKey(surface: surface, scene: flares.sceneNumber, isPortal: parameters.isPortal)
        _ = flares.add(
            key, fog: batchFog, colour: flare.colour, point: flare.origin, normal: flare.normal,
            viewOrigin: parameters.origin, window: window, eyeZ: eyeZ, time: time)
    }

    /// Tests and draws the flares of a view, after everything else in it (`RB_RenderFlares`).
    ///
    /// Each of the view's flares gets a depth test: a one-pixel quad over its pixel, 24 units nearer than it,
    /// drawn without colour and counted by the GPU; the next frame fades the flare by the answer (doc D-17). The
    /// flares still lit are drawn as squares of `flareShader` over the view, with no depth from the view's
    /// projection, as id's `qglOrtho` did: half `r_flareSize` 640ths of the view's width across, and wider near.
    ///
    /// - Parameters:
    ///   - parameters: The view's parameters.
    ///   - view: The view's index in the plan.
    ///   - time: The view's time in milliseconds.
    /// - Throws: `EngineError.drop` from drawing a flare.
    mutating func renderFlares(_ parameters: ViewParameters, view: Int, time: Int32) throws(EngineError) {
        guard worldSettings.drawsFlares else { return }
        let (tested, drawn) = flares.test(
            scene: flares.sceneNumber, isPortal: parameters.isPortal, time: time, fade: worldSettings.flareFade,
            results: flares.lastResults)
        let projection = Calibration.projectionMatrix(
            fieldOfViewX: parameters.fieldOfView.x, fieldOfViewY: parameters.fieldOfView.y,
            zNear: worldSettings.nearDistance, zFar: parameters.farDistance)
        for flare in tested { addDepthTest(flare, parameters: parameters, view: view, projection: projection) }
        guard !drawn.isEmpty else { return }
        let origin = SIMD2(Float(parameters.viewport.x), Float(parameters.viewport.y))
        let size = SIMD2(Float(parameters.viewport.z), Float(parameters.viewport.w))
        // qglOrtho over the viewport, -99999 to 99999 deep, so that every flare lands half way into the depth.
        let ortho = simd_float4x4(
            rows: [
                SIMD4(2 / size.x, 0, 0, -1 - 2 * origin.x / size.x),
                SIMD4(0, 2 / size.y, 0, -1 - 2 * origin.y / size.y),
                SIMD4(0, 0, -1 / 99_999, 0),
                SIMD4(0, 0, 0, 1),
            ])
        frame.transforms.append(Calibration.metalDepth * ortho)
        frame.clipPlanes.append(SIMD4(0, 0, 0, 1))
        batchOrientation = .world(viewOrigin: parameters.origin)
        batchPlacement = BatchPlacement(
            transform: frame.transforms.count - 1, view: view, viewOrigin: parameters.origin,
            worldViewOrigin: parameters.origin, viewAxis: parameters.axis,
            entity: StageEntity(colour: .zero, lightDirection: .zero), farDistance: parameters.farDistance)
        for flare in drawn {
            speeds.flareRenders += 1
            begin(registry.flareMaterial)
            batchFog = flare.fog
            batchVertices = Self.flareQuad(
                flare, viewportWidth: size.x, flareSize: worldSettings.flareSize, identityLight: identityLight)
            batchIndices = [0, 1, 2, 0, 2, 3]
            try endBatch()
        }
        batchMaterial = nil
        batchPlacement = nil
        batchFog = 0
    }

    /// Adds one flare's depth test, which the GPU runs in place of `RB_TestFlare`.
    ///
    /// The test is a quad over the flare's pixel at its depth less 24 units, which passes where the frame's
    /// surface there is no nearer. The quad is in clip space, drawn with an identity transform, without colour or depth writes.
    ///
    /// - Parameters:
    ///   - flare: The flare.
    ///   - parameters: The view's parameters.
    ///   - view: The view's index in the plan.
    ///   - projection: The view's projection.
    private mutating func addDepthTest(
        _ flare: Flare, parameters: ViewParameters, view: Int, projection: simd_float4x4
    ) {
        guard frame.flareTests < FlareTracker.capacity else { return }
        speeds.flareTests += 1
        let origin = SIMD2(Float(parameters.viewport.x), Float(parameters.viewport.y))
        let size = SIMD2(Float(parameters.viewport.z), Float(parameters.viewport.w))
        let low = 2 * (flare.window - origin) / size - 1
        let high = 2 * (flare.window + 1 - origin) / size - 1
        let distance = max(-flare.eyeZ - Self.flareDepthAllowance, worldSettings.nearDistance)
        let clip = projection * SIMD4(0, 0, -distance, 1)
        let depth = clip.z / clip.w
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        let white = SIMD4<UInt8>(255, 255, 255, 255)
        for corner in [SIMD2(low.x, low.y), SIMD2(low.x, high.y), SIMD2(high.x, high.y), SIMD2(high.x, low.y)] {
            frame.vertices.append(
                SurfaceVertex(position: Vector3(corner.x, corner.y, depth), normal: .zero, colour: white))
        }
        frame.indices += [0, 1, 2, 0, 2, 3]
        frame.transforms.append(matrix_identity_float4x4)
        frame.clipPlanes.append(SIMD4(0, 0, 0, 1))
        let scene = StageScene(
            time: 0, identityLight: identityLight, viewOrigin: parameters.origin, worldViewOrigin: parameters.origin,
            entity: StageEntity(colour: .zero, lightDirection: .zero))
        frame.draws.append(
            StageDraw(
                material: registry.flareMaterial, stage: 0, program: .constant(white, scene: scene, vertexCount: 4),
                key: Self.unchangedColourKey, writesDepth: false, depthTest: .lessOrEqual, culling: .none,
                texture0: registry.textures.builtIn.white, texture1: nil, film: nil,
                vertices: vertexStart..<frame.vertices.count, indices: indexStart..<frame.indices.count,
                transform: frame.transforms.count - 1, view: view, visibilityQuery: frame.flareTests))
        flares.tests.append(flare.key)
        frame.flareTests += 1
    }

    /// Returns the four corners of a flare's square, in window coordinates (`RB_RenderFlare`).
    ///
    /// The square is centred on the flare's pixel, `r_flareSize` 640ths of the view's width from the centre to
    /// each side plus a part that grows as the flare nears the viewer. Its colour is the flare's, times its
    /// intensity and `identityLight`, truncated to bytes as id's C did, without clamping.
    ///
    /// ```swift
    /// let corners = FramePlanner.flareQuad(flare, viewportWidth: 640, flareSize: 40, identityLight: 1)
    /// ```
    ///
    /// - Parameters:
    ///   - flare: The flare.
    ///   - viewportWidth: The view's width in pixels.
    ///   - flareSize: `r_flareSize`.
    ///   - identityLight: The light that leaves a texture as it is (`tr.identityLight`).
    /// - Returns: The corners, bottom-left first and then clockwise, with texture coordinates 0 to 1.
    static func flareQuad(
        _ flare: Flare, viewportWidth: Float, flareSize: Float, identityLight: Float
    ) -> [SurfaceVertex] {
        let scale = flare.drawIntensity * identityLight
        let channels = (0..<3).map { CConversion.byte(flare.colour[$0] * scale * 255) }
        let colour = SIMD4<UInt8>(channels[0], channels[1], channels[2], 255)
        let size = viewportWidth * (flareSize / 640 + 8 / -flare.eyeZ)
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(-1, -1), SIMD2(0, 0)), (SIMD2(-1, 1), SIMD2(0, 1)), (SIMD2(1, 1), SIMD2(1, 1)),
            (SIMD2(1, -1), SIMD2(1, 0)),
        ]
        return corners.map { corner, texture in
            let point = flare.window + corner * size
            return SurfaceVertex(
                position: Vector3(point.x, point.y, 0), normal: .zero, texture: texture, colour: colour)
        }
    }
}
