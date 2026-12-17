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
        var triangles: [(Int, Int, Int)] = []
        var darkEdges = Set<SIMD2<Int32>>()
        for first in stride(from: 0, to: batchIndices.count / 3 * 3, by: 3) {
            let (a, b, c) = (Int(batchIndices[first]), Int(batchIndices[first + 1]), Int(batchIndices[first + 2]))
            let normal = (points[b] - points[a]).cross(points[c] - points[a])
            guard normal.dot(light) <= 0 else { continue }
            triangles.append((a, b, c))
            for (start, end) in [(a, b), (b, c), (c, a)] { darkEdges.insert(SIMD2(Int32(start), Int32(end))) }
        }
        guard !triangles.isEmpty else { return }
        let far = { (index: Int) in UInt32(index + count) }
        var indices: [UInt32] = []
        for (a, b, c) in triangles {
            // The near end, turned round to face the light; the far end as it was.
            indices += [UInt32(a), UInt32(c), UInt32(b), far(a), far(b), far(c)]
            for (start, end) in [(a, b), (b, c), (c, a)] where !darkEdges.contains(SIMD2(Int32(end), Int32(start))) {
                indices += [UInt32(start), UInt32(end), far(end), UInt32(start), far(end), far(start)]
            }
        }
        let lengths = closedShadowLengths(points, light: light, placement: placement)
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        let grey = SIMD4<UInt8>(51, 51, 51, 255)
        frame.vertices += points.map { SurfaceVertex(position: $0, normal: .zero, colour: grey) }
        frame.vertices += zip(points, lengths).map {
            SurfaceVertex(position: $0 - light * $1, normal: .zero, colour: grey)
        }
        frame.indices += indices
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        // Hidden faces turned away from the viewer add, then hidden faces toward it take away; as in
        // ``addShadowVolume(placement:)``, Quake's winding makes the faces toward the viewer the ones culled as
        // ``MaterialDefinition/Culling/front`` leaves them out.
        for (culling, stencil) in [
            (MaterialDefinition.Culling.back, StencilUse.incrementHidden), (.front, .decrementHidden),
        ] {
            frame.draws.append(
                StageDraw(
                    material: registry.shadowMaterial, stage: 0,
                    program: .constant(grey, scene: scene, vertexCount: 2 * count), key: Self.unchangedColourKey,
                    writesDepth: false, depthTest: .lessOrEqual, culling: culling,
                    texture0: registry.textures.builtIn.white, texture1: nil, film: nil,
                    vertices: vertexStart..<frame.vertices.count, indices: indexStart..<frame.indices.count,
                    transform: placement.transform, view: placement.view, depthRange: placement.depthRange,
                    stencil: stencil))
        }
    }

    /// Returns how far each point of a `cg_shadows 5` volume is pushed away from the light, in the entity's units.
    ///
    /// The pushes are ``ShadowCasters/volumeLengths(of:towardLight:within:margin:minimum:)``'s, worked out in
    /// the world and scaled back into the entity's space.
    ///
    /// - Parameters:
    ///   - points: The batch's points, in the entity's space.
    ///   - light: The unit direction toward the light, in the entity's space.
    ///   - placement: The batch's placement.
    /// - Returns: One distance for each point: ``closedShadowMargin`` past the plane of the first world surface
    ///   under the batch's centre, from ``closedShadowMinimum`` to 512 units; 512 for each without such a surface.
    func closedShadowLengths(_ points: [Vector3], light: Vector3, placement: BatchPlacement) -> [Float] {
        let fallback = [Float](repeating: Self.shadowLength, count: points.count)
        guard let world = modelShadowWorld else { return fallback }
        let matrix = placement.worldFromEntity
        let turned = matrix * SIMD4(light, 0)
        let scale = simd_length(Vector3(turned.x, turned.y, turned.z))
        guard scale > 0 else { return fallback }
        let worldPoints = points.map { point in
            let placed = matrix * SIMD4(point, 1)
            return Vector3(placed.x, placed.y, placed.z)
        }
        guard
            let lengths = world.volumeLengths(
                of: worldPoints, towardLight: Vector3(turned.x, turned.y, turned.z) / scale,
                within: Self.shadowLength, margin: Self.closedShadowMargin, minimum: Self.closedShadowMinimum)
        else { return fallback }
        return lengths.map { $0 / scale }
    }
}
