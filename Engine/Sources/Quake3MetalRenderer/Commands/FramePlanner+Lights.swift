// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

extension FramePlanner {
    /// The pipelines of dynamic lights' passes: an additive light adds, any other multiplies what is there and
    /// adds it (`ProjectDlightTexture`, `tr_shade.c`).
    static let lightKeys = (
        additive: PipelineKey(sourceBlend: .one, destinationBlend: .one),
        modulated: PipelineKey(sourceBlend: .destinationColour, destinationBlend: .one)
    )

    /// Adds a pass for each dynamic light that touches the batch, after its material's stages
    /// (`ProjectDlightTexture`, `tr_shade.c`).
    ///
    /// Only opaque materials that allow it are lit (`RB_StageIteratorGeneric`). Each point gets coordinates in
    /// `*dlight` from its offset to the light, in the entity's space, and a colour that fades with height
    /// above or below the light; triangles whose three points are all off the same side of the light's box are
    /// left out. The passes test depth for equality, so only what the stages drew is lit. Points the deform
    /// kernel moves are moved here too, by the reference it equals, because id lit the deformed points.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - vertexStart: Where the batch's points start in the plan.
    ///   - deforms: The deforms the kernel runs over the batch, or `nil` for none.
    /// - Throws: `EngineError.drop` never in practice; the stage program's maths may throw for a bad wave.
    mutating func addLightPasses(
        _ material: Material, vertexStart: Int, deforms: DeformProgram? = nil
    ) throws(EngineError) {
        guard material.sort <= MaterialSort.opaque,
            material.surfaceFlags.isDisjoint(with: [.noDynamicLight, .sky]),
            let placement = batchPlacement
        else { return }
        let points = try deformedPoints(
            material, vertices: vertexStart..<(vertexStart + batchVertices.count), deforms: deforms)
        for (number, light) in viewLights.enumerated() where batchLights & (1 << number) != 0 {
            let scale = 1 / light.radius
            let colour = light.colour * 255
            var clips: [UInt8] = []
            clips.reserveCapacity(points.count)
            let lightStart = frame.vertices.count
            speeds.lightVertices += points.count
            for point in points {
                let distance = light.origin - point.point
                let texture = SIMD2<Float>(0.5 + distance.x * scale, 0.5 + distance.y * scale)
                var clip: UInt8 = 0
                if texture.x < 0 { clip |= 1 } else if texture.x > 1 { clip |= 2 }
                if texture.y < 0 { clip |= 4 } else if texture.y > 1 { clip |= 8 }
                var modulate: Float
                if distance.z > light.radius {
                    clip |= 16
                    modulate = 0
                } else if distance.z < -light.radius {
                    clip |= 32
                    modulate = 0
                } else {
                    let height = abs(distance.z)
                    modulate = height < light.radius * 0.5 ? 1 : 2 * (light.radius - height) * scale
                }
                clips.append(clip)
                let lit = SIMD4<UInt8>(
                    CConversion.byte(colour.x * modulate), CConversion.byte(colour.y * modulate),
                    CConversion.byte(colour.z * modulate), 255)
                frame.vertices.append(
                    SurfaceVertex(position: point.point, normal: .zero, texture: texture, colour: lit))
            }
            let indexStart = frame.indices.count
            var triangle = 0
            while triangle + 2 < batchIndices.count {
                let a = batchIndices[triangle]
                let b = batchIndices[triangle + 1]
                let c = batchIndices[triangle + 2]
                triangle += 3
                if clips[Int(a)] & clips[Int(b)] & clips[Int(c)] != 0 { continue }
                frame.indices += [a, b, c]
            }
            speeds.lightIndexes += frame.indices.count - indexStart
            speeds.totalIndexes += frame.indices.count - indexStart
            guard frame.indices.count > indexStart else {
                frame.vertices.removeSubrange(lightStart...)
                continue
            }
            let texture = registry.textures.builtIn.dynamicLight
            var stage = Self.rawStage(texture)
            stage.colour = .exactVertex
            stage.alpha = .identity
            let scene = StageScene(
                time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
                worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
            frame.draws.append(
                StageDraw(
                    material: material.handle, stage: material.stages.count,
                    program: try StageProgram(stage, of: material, scene: scene, vertexCount: points.count),
                    key: light.isAdditive ? Self.lightKeys.additive : Self.lightKeys.modulated, writesDepth: false,
                    depthTest: .equal, culling: material.culling, texture0: texture, texture1: nil, film: nil,
                    vertices: lightStart..<frame.vertices.count, indices: indexStart..<frame.indices.count,
                    transform: placement.transform, view: placement.view,
                    hasPolygonOffset: material.hasPolygonOffset, depthRange: placement.depthRange))
        }
    }
}
