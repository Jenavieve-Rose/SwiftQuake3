// SPDX-License-Identifier: GPL-2.0-or-later
// The repaired volume shadows of `cg_shadows 5` (doc D-23), mended from id's `RB_ShadowTessEnd`
// (`code/renderer/tr_shadows.c`).

import Quake3Assets
import Quake3Foundation
import simd

extension FramePlanner {
    /// The world units a `cg_shadows 5` volume reaches past the plane of the first surface under its model.
    static let closedShadowMargin: Float = 2

    /// The shortest a point of a `cg_shadows 5` volume is pushed from the model, in world units.
    static let closedShadowMinimum: Float = 4

    /// Draws the batch, a model's surface with the stencil shadow material, as a closed volume counted where it is
    /// hidden, with `cg_shadows 5` (doc D-23).
    ///
    /// id's volume (``addShadowVolume(placement:)``) is only the sides from the silhouette, counted where they are
    /// seen; it breaks with the viewer inside it, and darkens everything within 512 units of the model. Here the
    /// volume is closed: the triangles facing away from the light, turned round, as its near end; their copies
    /// pushed away from the light as its far end; and a side for every edge of those triangles that no other one
    /// shares the other way round. The two passes count the volume's faces where they are hidden behind what is
    /// drawn (``StencilUse/incrementHidden``, then ``StencilUse/decrementHidden``), with the depth clamped, so a
    /// near plane or far plane that cuts the volume doesn't change the count; a pixel ends non-zero when it lies
    /// inside a volume. Starting from the dark side keeps the lit side of the model out of its own volume.
    ///
    /// Each point is pushed until it is ``closedShadowMargin`` past the plane of the first world surface along the
    /// light from the batch's centre (``ShadowCasters/firstHit(from:along:within:)``), at least
    /// ``closedShadowMinimum`` and at most id's 512 units; with no surface within reach, or no world casters, all
    /// go 512. A shadow so ends at the floor under the model and doesn't fall on a floor below or the far side of
    /// a wall behind it. Batches of any size cast, as ioquake3's renderer lets them; id dropped those of 500 points
    /// or more.
    ///
    /// The triangles facing away from the light are found here; the rest of the volume is built in a
    /// ``ClosedShadowJob`` that ``finishClosedShadows()`` runs with the frame's others.
    ///
    /// ```swift
    /// if worldSettings.shadows == 5 { addClosedShadowVolume(placement: placement) }
    /// ```
    ///
    /// - Parameter placement: The batch's placement, whose entity gives the light's direction in its space and
    ///   whose ``BatchPlacement/worldFromEntity`` places it in the world.
    mutating func addClosedShadowVolume(placement: BatchPlacement) {
        let count = batchVertices.count
        guard count > 0 else { return }
        let light = placement.entity.lightDirection
        let points = batchVertices.map(\.point)
        var triangles: [SIMD3<UInt32>] = []
        for first in stride(from: 0, to: batchIndices.count / 3 * 3, by: 3) {
            let (a, b, c) = (batchIndices[first], batchIndices[first + 1], batchIndices[first + 2])
            let normal = (points[Int(b)] - points[Int(a)]).cross(points[Int(c)] - points[Int(a)])
            guard normal.dot(light) <= 0 else { continue }
            triangles.append(SIMD3(a, b, c))
        }
        guard !triangles.isEmpty else { return }
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        closedShadowJobs.append(
            ClosedShadowJob(
                firstDraw: frame.draws.count, points: points, triangles: triangles, light: light,
                worldFromEntity: placement.worldFromEntity))
        // Hidden faces turned away from the viewer add, then hidden faces toward it take away; as in
        // ``addShadowVolume(placement:)``, Quake's winding makes the faces toward the viewer the ones culled as
        // ``MaterialDefinition/Culling/front`` leaves them out. Their points and indexes come from the job, in
        // ``finishClosedShadows()``.
        for (culling, stencil) in [
            (MaterialDefinition.Culling.back, StencilUse.incrementHidden), (.front, .decrementHidden),
        ] {
            frame.draws.append(
                StageDraw(
                    material: registry.shadowMaterial, stage: 0,
                    program: .constant(ClosedShadowJob.colour, scene: scene, vertexCount: 2 * count),
                    key: Self.unchangedColourKey, writesDepth: false, depthTest: .lessOrEqual, culling: culling,
                    texture0: registry.textures.builtIn.white, texture1: nil, film: nil, vertices: 0..<0,
                    indices: 0..<0, transform: placement.transform, view: placement.view,
                    depthRange: placement.depthRange, stencil: stencil))
        }
    }

    /// Builds the frame's `cg_shadows 5` volumes, on several cores when `com_parallel` is on, and puts them in the
    /// frame in the order their batches came.
    ///
    /// ``addClosedShadowVolume(placement:)`` leaves each volume's two draws without points and records a
    /// ``ClosedShadowJob``; each job depends only on its own batch and the world's casters, so the volumes come out
    /// the same whichever core builds them. Their points and indexes go at the end of the frame's buffers, and the
    /// two draws are given their ranges. ``plan(_:)`` calls this once, when the frame's commands are planned.
    mutating func finishClosedShadows() {
        guard !closedShadowJobs.isEmpty else { return }
        let jobs = closedShadowJobs
        closedShadowJobs.removeAll(keepingCapacity: true)
        let world = modelShadowWorld
        let volumes = ParallelStage.mapNow(jobs, isParallel: worldSettings.isParallel) { job in job.volume(in: world) }
        for (job, volume) in zip(jobs, volumes) {
            let vertices = frame.vertices.count..<(frame.vertices.count + volume.vertices.count)
            let indices = frame.indices.count..<(frame.indices.count + volume.indices.count)
            frame.vertices += volume.vertices
            frame.indices += volume.indices
            for draw in job.firstDraw..<(job.firstDraw + 2) {
                frame.draws[draw].vertices = vertices
                frame.draws[draw].indices = indices
            }
        }
    }
}
