// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import simd

extension FramePlanner {
    /// Returns `true` if the open batch is drawn through volumetric fog's froxel volume; otherwise, `false`.
    ///
    /// Under `r_fog 2` (doc D-21) every batch of the frame's ``FramePlan/fogView`` whose line from the viewer may
    /// cross fog (``VolumetricSetup/mayCrossFog(_:)``) reads the volume: its faded stages and its fog pass then
    /// take the fog between the viewer and each pixel from the volume, in or out of id's fogs, the sky included.
    /// Other views, mirrors and portals among them, keep per-pixel fog (`r_fog 1`). The box is of the batch's
    /// vertices before deforms; a sky's are the sky brushes' own.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: The batch's placement.
    /// - Returns: Whether the batch reads the volume.
    func batchReadsVolume(_ material: Material, placement: BatchPlacement) -> Bool {
        guard let setup = volumetric, frame.volume != nil, let view = frame.fogView, placement.view == view else {
            return false
        }
        if setup.hasHaze { return true }
        var bounds = Bounds(containing: CollectionOfOne(placement.worldViewOrigin))
        for vertex in batchVertices {
            let position = SIMD4(vertex.position.x, vertex.position.y, vertex.position.z, 1)
            let point = placement.isEntity ? placement.worldFromEntity * position : position
            bounds.insert(Vector3(point.x, point.y, point.z))
        }
        return setup.mayCrossFog(bounds)
    }

    /// Returns the key a stage draws with when its batch reads volumetric fog's volume, and marks its program.
    ///
    /// The stage kernel then leaves the colour unfaded; a stage that a fog fades (its `fogAdjustment`, as id's
    /// `adjustColorsForFog`) draws with its key's ``PipelineKey/volumeVariant``, which fades it at each pixel by
    /// the volume's opacity there. Other stages keep their key, as do a sky's clouds, which the fog pass covers
    /// once they are all drawn.
    ///
    /// - Parameters:
    ///   - program: The stage's program.
    ///   - stage: The stage.
    ///   - key: The stage's own key.
    ///   - fades: `false` for a sky's clouds.
    /// - Returns: The key to draw with.
    func volumeFogged(_ program: inout StageProgram, stage: CompiledStage, key: PipelineKey, fades: Bool)
        -> PipelineKey
    {
        program.fogPerPixel = 1
        guard fades, let fade = PixelFog(stage.fogAdjustment) else { return key }
        var fogged = key
        fogged.pixelFog = fade
        fogged.readsVolume = true
        return fogged
    }

    /// Adds volumetric fog's fog pass over the batch just planned, in place of id's (`RB_FogPass`, `tr_shade.c`).
    ///
    /// The pass draws the volume's colour over the batch's own vertices, blended by the volume's opacity, only
    /// where the batch's own depth is (`FP_EQUAL`). It writes no depth. Opaque materials get one; a fog's own
    /// surfaces (`FP_LE`) need none, as the volume fogs what is behind them already, and materials id never fogs
    /// get none. A sky's clouds get one as its far box does (``skyVolumeFogPass(_:placement:depthRange:vertices:indices:)``).
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: The batch's placement.
    ///   - isSky: `true` when the batch is a sky's clouds.
    ///   - vertices: The batch's vertices in the frame.
    ///   - indices: The batch's indices in the frame.
    mutating func addVolumeFogPass(
        _ material: Material, placement: BatchPlacement, isSky: Bool, vertices: Range<Int>, indices: Range<Int>
    ) {
        if isSky {
            frame.draws.append(
                skyVolumeFogPass(
                    material, placement: placement, depthRange: placement.depthRange, vertices: vertices,
                    indices: indices))
        } else if material.fogPass == .equal {
            frame.draws.append(volumeFogPass(material, placement: placement, vertices: vertices, indices: indices))
        }
    }

    /// Returns volumetric fog's fog pass over part of a sky: its clouds, or a side of its far box.
    ///
    /// The sky writes no depth, so the pass tests as the sky does (`lessOrEqual`), from both sides, at the sky's
    /// depth range.
    ///
    /// - Parameters:
    ///   - material: The sky's material.
    ///   - placement: The batch's placement.
    ///   - depthRange: Where the sky is drawn in the depth buffer.
    ///   - vertices: The vertices in the frame.
    ///   - indices: The indices in the frame.
    /// - Returns: The draw.
    func skyVolumeFogPass(
        _ material: Material, placement: BatchPlacement, depthRange: Calibration.DepthRange, vertices: Range<Int>,
        indices: Range<Int>
    ) -> StageDraw {
        var pass = volumeFogPass(material, placement: placement, vertices: vertices, indices: indices)
        pass.depthTest = .lessOrEqual
        pass.culling = .none
        pass.hasPolygonOffset = false
        pass.depthRange = depthRange
        return pass
    }

    /// Returns volumetric fog's fog pass over vertices already in the frame, with the material's culling and id's
    /// `FP_EQUAL` depth test.
    ///
    /// - Parameters:
    ///   - material: The material the vertices are drawn with.
    ///   - placement: Their placement.
    ///   - vertices: The vertices in the frame.
    ///   - indices: The indices in the frame.
    /// - Returns: The draw, for the caller to change and add.
    func volumeFogPass(
        _ material: Material, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>
    ) -> StageDraw {
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        let program = StageProgram.constant(SIMD4(repeating: 255), scene: scene, vertexCount: vertices.count)
        return StageDraw(
            material: material.handle, stage: material.stages.count, program: program, key: .volumeFogPass,
            writesDepth: false, depthTest: .equal, culling: material.culling,
            texture0: registry.textures.builtIn.fog, texture1: nil, film: nil, vertices: vertices, indices: indices,
            transform: placement.transform, view: placement.view, hasPolygonOffset: material.hasPolygonOffset,
            depthRange: placement.depthRange)
    }
}
