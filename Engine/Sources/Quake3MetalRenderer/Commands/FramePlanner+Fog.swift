// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension FramePlanner {
    /// Returns the open batch's fog, worked out for its space and the view, or `nil` when it is in none.
    ///
    /// A batch is in a fog when its sort key says so and the world has that volume; 2D never is.
    ///
    /// - Parameter placement: The batch's placement.
    /// - Returns: The fog's vectors, which the stage programs and the fog pass read.
    func batchFogVectors(_ placement: BatchPlacement) -> FogVectors? {
        guard batchFog != 0, batchPlacement != nil, let world, world.fogs.indices.contains(batchFog) else {
            return nil
        }
        let fog = world.fogs[batchFog]
        return FogVectors(
            colour: fog.colour, distanceScale: fog.distanceScale, surface: fog.surface, orientation: batchOrientation,
            viewOrigin: placement.worldViewOrigin, viewAxis: placement.viewAxis)
    }

    /// Adds the fog pass over the batch just planned (`RB_FogPass`, `tr_shade.c`).
    ///
    /// The pass draws `*fog` in the fog's colour over the batch's own vertices, blended by its alpha. Opaque
    /// materials draw only where their own depth is (`FP_EQUAL`); others, and the fog's own surfaces, where
    /// nothing nearer is (`FP_LE`). It writes no depth.
    ///
    /// - Parameters:
    ///   - material: The batch's material, whose ``Material/fogPass`` is not `.none`.
    ///   - fog: The batch's fog.
    ///   - placement: The batch's placement.
    ///   - vertices: The batch's vertices in the frame.
    ///   - indices: The batch's indices in the frame.
    mutating func addFogPass(
        _ material: Material, fog: FogVectors, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>
    ) {
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        frame.draws.append(
            StageDraw(
                material: material.handle, stage: material.stages.count,
                program: StageProgram.fogPass(fog: fog, scene: scene, vertexCount: vertices.count),
                key: Self.rawKey, writesDepth: false,
                depthTest: material.fogPass == .equal ? .equal : .lessOrEqual, culling: material.culling,
                texture0: registry.textures.builtIn.fog, texture1: nil, film: nil, vertices: vertices,
                indices: indices, transform: placement.transform, view: placement.view,
                hasPolygonOffset: material.hasPolygonOffset, depthRange: placement.depthRange))
    }
}
