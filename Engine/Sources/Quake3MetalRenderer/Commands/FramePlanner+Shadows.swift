// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_shadows.c`.

import Quake3Assets
import Quake3Foundation
import simd

extension FramePlanner {
    /// The most edges one point of a volume shadow keeps (`MAX_EDGE_DEFS`); later ones are dropped.
    static let maximumEdgesPerPoint = 32

    /// How far a shadow volume reaches from the model, away from the light, in world units.
    static let shadowLength: Float = 512

    /// The pipeline of a volume shadow's passes: the colour stays as it was, as `qglColorMask` left it.
    static let unchangedColourKey = PipelineKey(sourceBlend: .zero, destinationBlend: .one)

    /// The pipeline of the darkening pass: the frame times the pass's colour (`GL_DST_COLOR`, `GL_ZERO`).
    static let darkeningKey = PipelineKey(sourceBlend: .destinationColour, destinationBlend: .zero)

    /// Draws the batch, a model's surface with the stencil shadow material, as the volume of its shadow
    /// (`RB_ShadowTessEnd`).
    ///
    /// Every point is copied 512 units away from the entity's light. Each triangle that faces the light gives
    /// its edges; an edge no other light-facing triangle shares the other way round is on the silhouette, and
    /// becomes a quad from the edge to its copy. The quads are drawn twice without colour: their sides toward
    /// the viewer add one to the stencil where they pass the depth test, and their sides away take one off.
    /// Pixels behind more fronts than backs are in shadow. A batch of 500 points or more has no shadow, as id's
    /// buffers had room for only twice 500.
    ///
    /// With `cg_shadows 5` the repaired volume of ``addClosedShadowVolume(placement:)`` is drawn instead.
    ///
    /// - Parameter placement: The batch's placement, whose entity gives the light's direction in its space.
    mutating func addShadowVolume(placement: BatchPlacement) {
        if worldSettings.shadows == 5 {
            addClosedShadowVolume(placement: placement)
            return
        }
        let count = batchVertices.count
        guard count < Self.batchVertexCapacity / 2 else { return }
        let light = placement.entity.lightDirection
        let points = batchVertices.map(\.point)
        var edges = [[(end: Int, facesLight: Bool)]](repeating: [], count: count)
        func addEdge(_ start: Int, _ end: Int, _ facesLight: Bool) {
            if edges[start].count < Self.maximumEdgesPerPoint { edges[start].append((end, facesLight)) }
        }
        for first in stride(from: 0, to: batchIndices.count / 3 * 3, by: 3) {
            let corners = (0..<3).map { Int(batchIndices[first + $0]) }
            let normal = (points[corners[1]] - points[corners[0]]).cross(points[corners[2]] - points[corners[0]])
            let facesLight = normal.dot(light) > 0
            addEdge(corners[0], corners[1], facesLight)
            addEdge(corners[1], corners[2], facesLight)
            addEdge(corners[2], corners[0], facesLight)
        }
        // R_RenderShadowEdges: a light-facing edge with no light-facing twin is on the silhouette.
        var indices: [UInt32] = []
        for start in 0..<count {
            for edge in edges[start] where edge.facesLight {
                let twinFacesLight = edges[edge.end].contains { $0.end == start && $0.facesLight }
                if twinFacesLight { continue }
                // The strip edge, its copy, the edge's end and its copy, as two triangles.
                let (a, b, c, d) = (start, start + count, edge.end, edge.end + count)
                indices += [a, b, c, c, b, d].map { UInt32($0) }
            }
        }
        guard !indices.isEmpty else { return }
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        let grey = SIMD4<UInt8>(51, 51, 51, 255)
        frame.vertices += points.map { SurfaceVertex(position: $0, normal: .zero, colour: grey) }
        frame.vertices += points.map {
            SurfaceVertex(position: $0 + light * -Self.shadowLength, normal: .zero, colour: grey)
        }
        frame.indices += indices
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        // id's `qglCullFace(GL_BACK)` drops Quake's fronts, since Quake winds its triangles the other way round from
        // OpenGL: so the increments are of the backs (``MaterialDefinition/Culling/front`` left out), then the
        // decrements of the fronts. A mirror's culling is turned round when the pass is encoded, as id swapped it.
        for (culling, stencil) in [(MaterialDefinition.Culling.front, StencilUse.increment), (.back, .decrement)] {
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

    /// Darkens every pixel of a view that a shadow volume left non-zero in the stencil, with `r_shadows 2`
    /// (`RB_ShadowFinish`), or the repaired volumes of `cg_shadows 5` (doc D-23).
    ///
    /// id drew a quad 10 units in front of the viewer, 100 each way, in 60 per cent grey, multiplying the
    /// frame by it and writing its depth where it drew. Shadows of several volumes overlap without darkening
    /// twice, because the pass comes once, after every surface of the view. The portal plane doesn't clip it.
    ///
    /// - Parameters:
    ///   - parameters: The view's parameters.
    ///   - view: The view's index in the plan.
    ///   - clipFromWorld: The view's projection times its view matrix.
    mutating func finishShadows(_ parameters: ViewParameters, view: Int, clipFromWorld: simd_float4x4) {
        guard worldSettings.shadows == 2 || worldSettings.shadows == 5 else { return }
        let axis = parameters.axis
        let centre = parameters.origin + axis.forward * 10
        // OpenGL's eye x is right, which is the viewer's left turned round.
        let corners: [SIMD2<Float>] = [SIMD2(-100, 100), SIMD2(100, 100), SIMD2(100, -100), SIMD2(-100, -100)]
        let grey = SIMD4<UInt8>(153, 153, 153, 255)
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        frame.vertices += corners.map {
            SurfaceVertex(position: centre + axis.left * -$0.x + axis.up * $0.y, normal: .zero, colour: grey)
        }
        frame.indices += [0, 1, 2, 0, 2, 3]
        frame.transforms.append(clipFromWorld)
        frame.clipPlanes.append(SIMD4(0, 0, 0, 1))
        let scene = StageScene(
            time: 0, identityLight: identityLight, viewOrigin: parameters.origin,
            worldViewOrigin: parameters.origin, entity: StageEntity(colour: .zero, lightDirection: .zero))
        frame.draws.append(
            StageDraw(
                material: registry.shadowMaterial, stage: 0,
                program: .constant(grey, scene: scene, vertexCount: 4), key: Self.darkeningKey, writesDepth: true,
                depthTest: .lessOrEqual, culling: .none, texture0: registry.textures.builtIn.white, texture1: nil,
                film: nil, vertices: vertexStart..<frame.vertices.count, indices: indexStart..<frame.indices.count,
                transform: frame.transforms.count - 1, view: view, stencil: .shadowed))
    }
}
