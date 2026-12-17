// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension FramePlanner {
    /// Draws a batch of sky triangles' far box, and puts the cloud layer in the batch in their place
    /// (`RB_StageIteratorSky`, `tr_sky.c`).
    ///
    /// The triangles only say which parts of the sky the view sees (``SkyMaths/bounds(of:)``). The far box is
    /// drawn at once, side by side, with its own images lit by the identity light, unblended, testing depth without
    /// writing it. Then the batch holds the clouds, which the material's stages draw as any batch's; with no cloud
    /// stages the batch is left empty. Under volumetric fog the volume's fog pass goes over the clouds once they
    /// are drawn, or over each side of the box when the sky has no clouds.
    ///
    /// - Parameters:
    ///   - material: The sky's material.
    ///   - placement: The batch's placement, the world's.
    ///   - depthRange: Where the sky is drawn in the depth buffer: the far end, or the near end for `r_showsky`.
    ///   - readsVolume: `true` when the sky is fogged by volumetric fog's froxel volume.
    /// - Throws: `EngineError.drop` never in practice; the stage program's maths may throw for a bad wave.
    mutating func prepareSky(
        _ material: Material, placement: BatchPlacement, depthRange: Calibration.DepthRange, readsVolume: Bool
    ) throws(EngineError) {
        let eye = placement.worldViewOrigin
        let points = batchIndices.map { batchVertices[Int($0)].point - eye }
        let bounds = SkyMaths.bounds(of: points)
        batchVertices.removeAll(keepingCapacity: true)
        batchIndices.removeAll(keepingCapacity: true)
        guard let sky = material.sky else { return }
        let hasClouds = sky.cloudHeight != 0 && !material.stages.isEmpty
        if let first = sky.outerBox.first, first != registry.textures.builtIn.defaultTexture {
            for side in SkyMaths.boxSides(bounds, farDistance: placement.farDistance) {
                try addBoxSide(
                    side, texture: sky.outerBox[SkyMaths.imageOrder[side.squares.side]], material: material,
                    placement: placement, depthRange: depthRange, readsVolume: readsVolume && !hasClouds)
            }
        }
        guard hasClouds else { return }
        if cloudTables[sky.cloudHeight] == nil {
            cloudTables[sky.cloudHeight] = SkyMaths.cloudCoordinates(height: sky.cloudHeight)
        }
        let clouds = SkyMaths.clouds(
            bounds, farDistance: placement.farDistance, coordinates: cloudTables[sky.cloudHeight] ?? [],
            stageCount: material.stages.count)
        guard clouds.points.count < Self.batchVertexCapacity, clouds.indexes.count < Self.batchIndexCapacity else {
            throw .drop("SHADER_MAX_VERTEXES hit in FillCloudySkySide()\n")
        }
        for (point, coordinates) in zip(clouds.points, clouds.coordinates) {
            // id left the clouds' colours as the last surface had them; the port's are white.
            batchVertices.append(
                SurfaceVertex(position: point + eye, normal: .zero, texture: coordinates, colour: [255, 255, 255, 255]))
        }
        batchIndices = clouds.indexes
    }

    /// Draws one side of the far box as a pass of its own (`DrawSkySide`).
    ///
    /// - Parameters:
    ///   - side: The side's squares and points.
    ///   - texture: The side's image.
    ///   - material: The sky's material, which names the pass.
    ///   - placement: The batch's placement.
    ///   - depthRange: Where the sky is drawn in the depth buffer.
    ///   - readsVolume: `true` to draw the volume's fog pass over the side.
    /// - Throws: `EngineError.drop` never in practice; the stage program's maths may throw for a bad wave.
    private mutating func addBoxSide(
        _ side: SkyMaths.BoxSide, texture: TextureHandle, material: Material, placement: BatchPlacement,
        depthRange: Calibration.DepthRange, readsVolume: Bool
    ) throws(EngineError) {
        let eye = placement.worldViewOrigin
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        for (point, coordinates) in zip(side.points, side.coordinates) {
            frame.vertices.append(
                SurfaceVertex(position: point + eye, normal: .zero, texture: coordinates, colour: [255, 255, 255, 255]))
        }
        let width = UInt32(side.squares.maximum.x - side.squares.minimum.x + 1)
        let height = UInt32(side.squares.maximum.y - side.squares.minimum.y + 1)
        for row in 0..<height - 1 {
            for column in 0..<width - 1 {
                // Two triangles of the strip: this row and the next, this column and the next.
                let corner = row * width + column
                frame.indices += [corner, corner + width, corner + 1, corner + 1, corner + width, corner + width + 1]
            }
        }
        var stage = Self.rawStage(texture)
        stage.sourceBlend = nil
        stage.destinationBlend = nil
        stage.depthTest = .lessOrEqual
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        frame.draws.append(
            StageDraw(
                material: material.handle, stage: material.stages.count,
                program: try StageProgram(stage, of: material, scene: scene, vertexCount: side.points.count),
                key: PipelineKey(), writesDepth: false, depthTest: .lessOrEqual, culling: .none, texture0: texture,
                texture1: nil, film: nil, vertices: vertexStart..<frame.vertices.count,
                indices: indexStart..<frame.indices.count, transform: placement.transform, view: placement.view,
                hasPolygonOffset: false, depthRange: depthRange))
        if readsVolume {
            frame.draws.append(
                skyVolumeFogPass(
                    material, placement: placement, depthRange: depthRange,
                    vertices: vertexStart..<frame.vertices.count, indices: indexStart..<frame.indices.count))
        }
    }
}
