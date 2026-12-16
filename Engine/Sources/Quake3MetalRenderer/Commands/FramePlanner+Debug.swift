// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_shade.c`.

import Quake3Commands
import Quake3Foundation

extension FramePlanner {
    /// Draws the batch's debug views over everything, after its stages.
    ///
    /// These are `DrawTris` and `DrawNormals`, which `RB_EndSurface` called. With `r_showtris` the batch's triangles are outlined; with `r_shownormals` each point's normal is a line 2
    /// units long. Both are white, at the nearest depth (`qglDepthRange( 0, 0 )`), writing depth and replacing
    /// colour, with the culling the batch's material left. The outline shares the batch's points, so the GPU's
    /// deforms move it too; the normals start from the points the deforms make, found on the CPU.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: The batch's placement.
    ///   - vertices: The batch's points in the plan.
    ///   - indices: The batch's triangles in the plan.
    ///   - deforms: The deforms the GPU runs over the batch, or `nil` for none.
    /// - Throws: `EngineError.drop` from a deform's maths.
    mutating func addDebugViews(
        _ material: Material, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>,
        deforms: DeformProgram?
    ) throws(EngineError) {
        guard worldSettings.showsTriangles || worldSettings.showsNormals else { return }
        let white = SIMD4<UInt8>(255, 255, 255, 255)
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        func draw(_ vertices: Range<Int>, _ indices: Range<Int>, _ primitive: DrawPrimitive) -> StageDraw {
            StageDraw(
                material: material.handle, stage: 0,
                program: .constant(white, scene: scene, vertexCount: vertices.count), key: PipelineKey(),
                writesDepth: true, depthTest: .lessOrEqual, culling: material.culling,
                texture0: registry.textures.builtIn.white, texture1: nil, film: nil, vertices: vertices,
                indices: indices, transform: placement.transform, view: placement.view, depthRange: .nearest,
                primitive: primitive)
        }
        if worldSettings.showsTriangles { frame.draws.append(draw(vertices, indices, .triangleEdges)) }
        guard worldSettings.showsNormals else { return }
        let points = try deformedPoints(material, vertices: vertices, deforms: deforms)
        let start = frame.vertices.count
        let indexStart = frame.indices.count
        for point in points {
            let normal = Vector3(point.normal.x, point.normal.y, point.normal.z)
            frame.vertices.append(SurfaceVertex(position: point.point, normal: normal, colour: white))
            // VectorMA( xyz, 2, normal ).
            frame.vertices.append(SurfaceVertex(position: point.point + normal * 2, normal: normal, colour: white))
        }
        frame.indices += (0..<UInt32(2 * points.count)).map { $0 }
        frame.draws.append(draw(start..<frame.vertices.count, indexStart..<frame.indices.count, .lines))
    }

    /// Returns the batch's points as the GPU's deforms leave them, worked out on the CPU with ``DeformMaths``.
    ///
    /// The deforms the CPU already ran are in the plan's points; the rest are the ones the deform kernel runs.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - vertices: The batch's points in the plan.
    ///   - deforms: The deforms the GPU runs over the batch, or `nil` for none.
    /// - Returns: The points.
    /// - Throws: `EngineError.drop` from a deform's maths.
    func deformedPoints(
        _ material: Material, vertices: Range<Int>, deforms: DeformProgram?
    ) throws(EngineError) -> [SurfaceVertex] {
        var points = Array(frame.vertices[vertices])
        guard deforms != nil, let placement = batchPlacement else { return points }
        var scene = placement.deform
        scene.time = batchTime
        var notices: [ConsoleNotice] = []
        var indexes = batchIndices
        try DeformMaths.deform(
            &points, indexes: &indexes, deforms: material.deforms[DeformMaths.cpuCount(material.deforms)...],
            material: material.name, scene: scene, notices: &notices)
        return points
    }
}
